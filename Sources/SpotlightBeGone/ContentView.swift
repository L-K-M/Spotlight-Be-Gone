import AppKit
import SwiftUI
import SpotlightCore

private enum Page: Hashable {
    case cpu, service, log, volume(String)
}

struct ContentView: View {
    @Environment(\.scenePhase) private var phase
    @StateObject private var model = AppModel()
    @StateObject private var cpu = CPUMonitor()
    @State private var page: Page = .cpu
    @State private var pending: OperationRequest?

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
                        case .service:
                            if let service = model.snapshot?.service {
                                ServiceView(service: service, unloadBlockedBySIP: model.unloadBlockedBySIP) { pending = OperationRequest($0) }
                                    .disabled(model.running != nil)
                            } else { loading }
                        case .volume(let path):
                            if let volume = model.snapshot?.volumes.first(where: { $0.path == path }) {
                                VolumeView(volume: volume) { kind, size in
                                    pending = OperationRequest(kind, volume: volume, indexSize: size)
                                }
                                    .disabled(model.running != nil)
                            } else if model.snapshot == nil { loading }
                            else { ContentUnavailableView("Volume disconnected", systemImage: "externaldrive.badge.xmark") }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24).padding(.top, 16).padding(.bottom, 22)
                }.id(page)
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
        .sheet(item: $pending) { request in
            ConfirmView(request: request, busy: model.refreshing || model.running != nil) {
                pending = nil
            } apply: {
                pending = nil
                Task { await model.apply(request) }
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
                                   subtitle: sidebarStatus(volume.indexing))
                        }
                    } else {
                        Text("Reading volumes…").font(.caption).foregroundStyle(.white.opacity(0.72)).padding(.leading, 12)
                    }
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

    private func navRow(_ destination: Page, title: String, symbol: String, subtitle: String? = nil) -> some View {
        let active = page == destination
        return Button {
            page = destination
        } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol).frame(width: 17).font(.system(size: 15))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 13, weight: active ? .semibold : .medium)).lineLimit(2)
                    if let subtitle { Text(subtitle).font(.caption).foregroundStyle(active ? Color.evergreen.opacity(0.85) : Color.fieldPaper.opacity(0.76)) }
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(active ? Color.evergreen : Color.fieldPaper)
            .padding(.horizontal, 10).padding(.vertical, subtitle == nil ? 8 : 9)
            .background(active ? Color.marigold : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
    }

    private var loading: some View {
        HStack { ProgressView().controlSize(.small); Text("Reading Spotlight status…") }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if model.refreshing || model.running != nil {
                ProgressView().controlSize(.mini)
            } else {
                Image(systemName: "clock").foregroundStyle(.secondary)
            }
            if let running = model.running { Text("\(running.kind.rawValue) · \(running.targetName)…") }
            else if let snapshot = model.snapshot { Text("Status checked \(snapshot.date.formatted(date: .omitted, time: .standard))") }
            else { Text("Reading system status…") }
            Spacer()
            Button { Task { await model.refresh() } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                .keyboardShortcut("r").disabled(model.refreshing || model.running != nil)
        }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 18).padding(.vertical, 8)
    }
}
