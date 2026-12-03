import AppKit
import SwiftUI
import SpotlightCore

private enum Page: Hashable {
    case cpu, service, log, remembered, volume(String)
}

private enum PendingChange: Identifiable {
    case operation(OperationRequest)
    case remember(Volume)
    case forget(RememberedDrive)

    var id: String {
        switch self {
        case .operation(let request): return request.id.uuidString
        case .remember(let volume): return "remember/" + (volume.uuid ?? volume.path)
        case .forget(let rule): return "forget/" + rule.id.uuidString
        }
    }
}

struct ContentView: View {
    @Environment(\.scenePhase) private var phase
    @StateObject private var model = AppModel()
    @StateObject private var cpu = CPUMonitor()
    @State private var page: Page = .cpu
    @State private var pending: PendingChange?

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            VStack(spacing: 0) {
                ScrollView {
                    Group {
                        switch page {
                        case .cpu:
                            CPUView(monitor: cpu, snapshot: model.snapshot) { page = .volume($0.path) }
                        case .log:
                            LogView(entries: model.entries)
                        case .remembered:
                            RememberedDrivesView(rules: model.rules, volumes: model.snapshot?.volumes,
                                                 error: model.ruleError, busy: model.ruleBusy || model.running != nil) {
                                pending = .forget($0)
                            }
                        case .service:
                            if let service = model.snapshot?.service {
                                ServiceView(service: service, unloadBlockedBySIP: model.unloadBlockedBySIP) { pending = .operation(OperationRequest($0)) }
                                    .disabled(model.running != nil || model.ruleBusy)
                            } else { loading }
                        case .volume(let path):
                            if let volume = model.snapshot?.volumes.first(where: { $0.path == path }) {
                                VolumeView(volume: volume, rule: rule(for: volume),
                                           remember: { pending = .remember(volume) },
                                           manageRules: { page = .remembered }) { kind, size in
                                    pending = .operation(OperationRequest(kind, volume: volume, indexSize: size))
                                }
                                .disabled(model.running != nil || model.ruleBusy)
                            } else if model.snapshot == nil { loading }
                            else { ContentUnavailableView("Volume disconnected", systemImage: "externaldrive.badge.xmark") }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24).padding(.top, 16).padding(.bottom, 22)
                }.id(page)
                if let error = model.ruleError, page != .remembered {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                        Text(error).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                        Button("View remembered drives") { page = .remembered }
                    }
                    .font(.callout).padding(12).background(.regularMaterial)
                }
                if let entry = model.notice, page != .log {
                    HStack(spacing: 10) {
                        Image(systemName: entry.outcome.symbol).foregroundStyle(entry.outcome.color)
                        Text("\(entry.request.kind.rawValue) · \(entry.outcome.rawValue)").lineLimit(2)
                        Spacer()
                        Button("View log") {
                            page = .log
                            model.notice = nil
                        }
                        Button { model.notice = nil } label: { Image(systemName: "xmark") }
                            .buttonStyle(.plain).accessibilityLabel("Dismiss status")
                    }
                    .font(.callout).padding(12).background(.regularMaterial)
                }
                Divider()
                footer
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.fieldGround)
        }
        .tint(.leaf)
        .sheet(item: $pending) { change in
            let busy = model.refreshing || model.running != nil || model.ruleBusy
            switch change {
            case .operation(let request):
                ConfirmView(request: request, managed: request.volume.flatMap(rule(for:)) != nil, busy: busy) {
                    pending = nil
                } apply: { remember in
                    pending = nil
                    Task { await model.apply(request, remember: remember) }
                }
            case .remember(let volume):
                RuleConfirmation(name: volume.name, uuid: volume.uuid, forgetting: false, busy: busy) {
                    pending = nil
                } apply: {
                    pending = nil
                    Task { await model.remember(volume) }
                }
            case .forget(let rule):
                RuleConfirmation(name: rule.name, uuid: rule.id.uuidString, forgetting: true, busy: busy) {
                    pending = nil
                } apply: {
                    pending = nil
                    Task { await model.forget(rule.id) }
                }
            }
        }
        .task { await cpu.sampleWhileWindowOpen() }
        .task(id: phase) {
            guard phase == .active || model.snapshot == nil else { return }
            repeat {
                if pending == nil { await model.refresh() }
                try? await Task.sleep(for: .seconds(15))
            } while !Task.isCancelled && phase == .active
        }
    }

    private func rule(for volume: Volume) -> RememberedDrive? {
        guard let uuid = volume.uuid.flatMap(UUID.init(uuidString:)) else { return nil }
        return model.rules.first { $0.id == uuid }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 9) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: -3) {
                        Text("Spotlight").font(.system(size: 14, weight: .bold, design: .serif))
                        Text("Be Gone!").font(.system(size: 27, weight: .heavy, design: .serif)).italic().tracking(-1)
                    }.foregroundStyle(Color.fieldPaper)
                }
                HStack(spacing: 8) {
                    FieldStripe().frame(width: 23)
                    Text("PEST CONTROL").font(.system(size: 10, weight: .bold, design: .monospaced)).tracking(1.45).fixedSize()
                        .foregroundStyle(Color.marigold)
                    FieldStripe()
                }.padding(.horizontal, 4)
            }
            .padding(.horizontal, 15).padding(.top, 13).padding(.bottom, 22)
            .accessibilityElement(children: .ignore).accessibilityLabel("Spotlight Be Gone pest control")
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    sectionTitle("Monitor")
                    navRow(.cpu, title: "CPU activity", symbol: "waveform.path.ecg")
                    navRow(.service, title: "System service", symbol: "gearshape.2")
                    sectionTitle("Volumes").padding(.top, 19)
                    if let snapshot = model.snapshot {
                        ForEach(snapshot.volumes) { volume in
                            navRow(.volume(volume.path), title: volume.name,
                                   symbol: volume.path == "/" ? "internaldrive" : "externaldrive",
                                   subtitle: sidebarStatus(volume.indexing), status: volume.indexing)
                        }
                    } else {
                        Text("Reading volumes…").font(.caption).foregroundStyle(.white.opacity(0.72)).padding(.leading, 12)
                    }
                    navRow(.remembered, title: "Remembered drives", symbol: "bookmark")
                    sectionTitle("History").padding(.top, 19)
                    navRow(.log, title: "Action log", symbol: "clock.arrow.circlepath")
                }.padding(.horizontal, 10)
            }
            HStack(spacing: 7) {
                Image(systemName: "desktopcomputer")
                let version = ProcessInfo.processInfo.operatingSystemVersion
                Text("macOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)")
            }.font(.caption).foregroundStyle(.white.opacity(0.7)).padding(.horizontal, 22).padding(.vertical, 16)
        }
        .frame(width: 214).frame(maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(.white)
        .background(LinearGradient(colors: [.evergreen, Color(red: 0.06, green: 0.18, blue: 0.16)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea())
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title.uppercased()).font(.system(size: 10, weight: .bold, design: .monospaced)).tracking(1.1)
            .foregroundStyle(Color.fieldPaper.opacity(0.68)).padding(.leading, 11).padding(.bottom, 3)
    }

    private func sidebarStatus(_ state: IndexingState) -> String {
        switch state {
        case .enabled: return "Indexing on"
        case .disabled: return "Indexing off"
        case .searchDisabled: return "Indexing & search off"
        case .unknown: return "Status unknown"
        }
    }

    // ⌘1 to ⌘9 follow the sidebar from the top, as mailboxes do in Mail.
    private var sidebarOrder: [Page] {
        [.cpu, .service] + (model.snapshot?.volumes.map { Page.volume($0.path) } ?? []) + [.remembered, .log]
    }

    private func navRow(_ destination: Page, title: String, symbol: String, subtitle: String? = nil,
                        status: IndexingState? = nil) -> some View {
        let active = page == destination
        let number = sidebarOrder.firstIndex(of: destination).flatMap { $0 < 9 ? $0 + 1 : nil }
        return Button {
            page = destination
        } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol).frame(width: 17).font(.system(size: 15))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 13, weight: active ? .semibold : .medium)).lineLimit(2)
                    if let subtitle {
                        HStack(spacing: 5) {
                            if let status { IndexingGlyph(state: status) }
                            Text(subtitle).font(.caption)
                        }
                        .foregroundStyle(active ? Color.evergreen.opacity(0.85) : Color.fieldPaper.opacity(0.76))
                    }
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(active ? Color.evergreen : Color.fieldPaper)
            .padding(.horizontal, 10).padding(.vertical, subtitle == nil ? 8 : 9)
            .background(active ? Color.marigold : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
        .modifier(NumberShortcut(number: number))
        .help(number.map { "\(title) (⌘\($0))" } ?? title)
    }

    private var loading: some View {
        HStack { ProgressView().controlSize(.small); Text("Reading Spotlight status…") }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if model.refreshing || model.running != nil || model.ruleBusy {
                ProgressView().controlSize(.mini)
            } else {
                Image(systemName: "clock").foregroundStyle(.secondary)
            }
            if let running = model.running { Text("\(running.kind.rawValue) · \(running.targetName)…") }
            else if model.ruleBusy { Text("Updating remembered drives…") }
            else if let snapshot = model.snapshot { Text("Status checked \(snapshot.date.formatted(date: .omitted, time: .standard))") }
            else { Text("Reading system status…") }
            Spacer()
            Button { Task { await model.refresh() } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                .keyboardShortcut("r").disabled(model.refreshing || model.running != nil || model.ruleBusy)
        }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 18).padding(.vertical, 8)
    }
}

private struct NumberShortcut: ViewModifier {
    let number: Int?

    func body(content: Content) -> some View {
        if let number, let digit = String(number).first {
            content.keyboardShortcut(KeyEquivalent(digit), modifiers: .command)
        } else {
            content
        }
    }
}

/// A shape-coded indexing state that stays legible on the dark sidebar and the
/// marigold selection alike: filled for on, a ring for off, a question mark for unknown.
private struct IndexingGlyph: View {
    let state: IndexingState

    var body: some View {
        Group {
            switch state {
            case .enabled: Circle().frame(width: 6, height: 6)
            case .disabled, .searchDisabled: Circle().strokeBorder(lineWidth: 1.2).frame(width: 7, height: 7)
            case .unknown: Image(systemName: "questionmark").font(.system(size: 7, weight: .heavy))
            }
        }
        .frame(width: 8)
        .accessibilityHidden(true)
    }
}
