import AppKit
import Combine
import SwiftUI
import SpotlightCore

private enum Page: Hashable {
    case cpu, service, log, remembered, volume(String)

    // The sidebar reopens on the page the user left.
    private static let storageKey = "selectedPage"

    var stored: String {
        switch self {
        case .cpu: return "cpu"
        case .service: return "service"
        case .log: return "log"
        case .remembered: return "remembered"
        case .volume(let path): return "volume:" + path
        }
    }

    init(stored: String) {
        switch stored {
        case "service": self = .service
        case "log": self = .log
        case "remembered": self = .remembered
        case let value where value.hasPrefix("volume:"): self = .volume(String(value.dropFirst("volume:".count)))
        default: self = .cpu
        }
    }

    static func restore() -> Page {
        Page(stored: UserDefaults.standard.string(forKey: storageKey) ?? "")
    }

    func persist() {
        UserDefaults.standard.set(stored, forKey: Self.storageKey)
    }
}

private enum PendingChange: Identifiable {
    case operation(OperationRequest)
    case turnOff([OperationRequest])
    case remember(Volume)
    case forget(RememberedDrive)

    var id: String {
        switch self {
        case .operation(let request): return request.id.uuidString
        case .turnOff(let requests): return "turnOff/" + requests.map(\.id.uuidString).joined(separator: "/")
        case .remember(let volume): return "remember/" + (volume.uuid ?? volume.path)
        case .forget(let rule): return "forget/" + rule.id.uuidString
        }
    }
}

private struct SidebarRow: View {
    let title: String
    let symbol: String
    let subtitle: String?
    /// A volume's indexing state, drawn as a glyph before its subtitle.
    let status: IndexingState?
    let active: Bool
    let shortcut: KeyEquivalent?
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        if let shortcut { button.keyboardShortcut(shortcut, modifiers: .command) } else { button }
    }

    private var button: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).frame(width: 17).font(.system(size: 15))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 13, weight: active ? .semibold : .medium))
                        .lineLimit(subtitle == nil ? 1 : 2).truncationMode(.middle).minimumScaleFactor(0.9)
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
            .background(active ? Color.marigold : (hovered ? Color.fieldPaper.opacity(0.12) : .clear),
                        in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityAddTraits(active ? .isSelected : [])
        // The tooltip shows a truncated volume name in full and a fixed page's shortcut.
        .help(shortcut.map { "\(title) (⌘\($0.character))" } ?? title)
    }
}

struct ContentView: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var model = AppModel()
    // Not observed here: a sample every 3 seconds would re-render the whole window.
    // CPUView and the service page's sample reader observe the monitor themselves.
    let cpu: CPUMonitor
    @State private var page: Page = Page.restore()
    @State private var pending: PendingChange?
    // Index sizes outlive a volume page. Only VolumeView observes them.
    @State private var sizes = IndexSizeCache()
    // A restored volume page falls back to the overview once the first snapshot shows
    // the disk is not connected; a disk that disappears later keeps its own page.
    @State private var restoredPage = Page.restore()

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            VStack(spacing: 0) {
                ScrollView {
                    Group {
                        switch page {
                        case .cpu:
                            CPUView(monitor: cpu, snapshot: model.snapshot, busy: model.running != nil || model.ruleBusy,
                                    turnOff: { disks in pending = .turnOff(disks.map { OperationRequest(.stopIndexing, volume: $0) }) },
                                    selectVolume: { page = .volume($0.path) })
                        case .log:
                            LogView(entries: model.entries, report: { diagnosticReport })
                        case .remembered:
                            RememberedDrivesView(rules: model.rules, volumes: model.snapshot?.volumes,
                                                 error: model.ruleError, busy: model.ruleBusy || model.running != nil) {
                                pending = .forget($0)
                            }
                        case .service:
                            if let service = model.snapshot?.service {
                                LatestSample(monitor: cpu) { sample in
                                    ServiceView(service: service, sample: sample,
                                                unloadBlockedBySIP: model.unloadBlockedBySIP,
                                                request: { pending = .operation(OperationRequest($0)) },
                                                refresh: { Task { await model.refresh(.user) } })
                                }
                                .disabled(model.running != nil || model.ruleBusy)
                            } else { loading }
                        case .volume(let path):
                            if let volume = model.snapshot?.volumes.first(where: { $0.path == path }) {
                                VolumeView(volume: volume, rule: rule(for: volume), sizes: sizes,
                                           remember: { pending = .remember(volume) },
                                           manageRules: { page = .remembered }, openService: { page = .service }) { kind, size in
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
                if let notice = model.notice, page != .log {
                    HStack(spacing: 10) {
                        Image(systemName: notice.outcome.symbol).foregroundStyle(notice.outcome.color)
                        Text(verbatim: notice.text).lineLimit(2).help(notice.text)
                        Spacer()
                        Button("View log") {
                            page = .log
                            model.notice = nil
                        }
                        Button { model.notice = nil } label: { Image(systemName: "xmark") }
                            .buttonStyle(.plain).accessibilityLabel("Dismiss status")
                    }
                    .font(.callout).padding(12).background(.regularMaterial)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                Divider()
                footer
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: model.notice?.id)
            .background(Color.fieldGround)
        }
        .tint(.leaf)
        // A settled result has done its job once read; a failure or an unconfirmed
        // change stays until it is dismissed.
        .task(id: model.notice?.id) {
            guard let notice = model.notice, Self.settledOutcomes.contains(notice.outcome) else { return }
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled, model.notice?.id == notice.id { model.notice = nil }
        }
        .onChange(of: page) { _, selected in
            selected.persist()
            // The log shows the same entry at the top, so the banner is spent once visited.
            if selected == .log { model.notice = nil }
        }
        .onChange(of: model.snapshot?.volumes) { _, volumes in
            guard let volumes else { return }
            if case .volume(let path) = restoredPage, !volumes.contains(where: { $0.path == path }) { page = .cpu }
            restoredPage = .cpu
        }
        .sheet(item: $pending) { change in
            // A background refresh no longer blocks confirming: the change waits for it.
            let busy = model.running != nil || model.ruleBusy
            switch change {
            case .operation(let request):
                ConfirmView(request: request, managed: request.volume.flatMap(rule(for:)) != nil, busy: busy) {
                    pending = nil
                } apply: { remember in
                    pending = nil
                    Task { await apply(request, remember: remember) }
                }
            case .turnOff(let requests):
                TurnOffConfirmation(requests: requests, busy: busy) {
                    pending = nil
                } apply: {
                    pending = nil
                    Task { await model.turnOff(requests) }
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
        .onReceive(mountEvents) { _ in Task { await model.refresh() } }
        .task(id: phase) {
            guard phase == .active || model.snapshot == nil else { return }
            repeat {
                if pending == nil { await model.refresh() }
                try? await Task.sleep(for: .seconds(15))
            } while !Task.isCancelled && phase == .active
        }
    }

    private func apply(_ request: OperationRequest, remember: Bool) async {
        await model.apply(request, remember: remember)
        guard let volume = request.volume, let entry = model.entries.first, entry.request.id == request.id,
              IndexSizeCache.changeOutdatesReadings(request.kind, outcome: entry.outcome) else { return }
        sizes.discardReadings(for: volume)
    }

    private static let settledOutcomes: Set<OperationOutcome> = [.verified, .requested, .cancelled]

    // A disk that arrives or leaves should show up at once, not on the next 15-second
    // poll. Mounts arrive in bursts and a new volume needs a moment before mdutil
    // can answer for it, so the events are held back briefly.
    private var mountEvents: AnyPublisher<Notification, Never> {
        let center = NSWorkspace.shared.notificationCenter
        let events = [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification,
                      NSWorkspace.didRenameVolumeNotification].map { center.publisher(for: $0) }
        return Publishers.MergeMany(events).debounce(for: .seconds(1), scheduler: RunLoop.main).eraseToAnyPublisher()
    }

    private var diagnosticReport: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        let system = ProcessInfo.processInfo.operatingSystemVersion
        return DiagnosticReport.text(
            snapshot: model.snapshot, rules: model.rules, sample: cpu.history.last,
            versions: .init(app: build.map { "\(version) (\($0))" } ?? version,
                            system: "\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)"))
    }

    private func rule(for volume: Volume) -> RememberedDrive? {
        guard let uuid = volume.uuid.flatMap(UUID.init(uuidString:)) else { return nil }
        return model.rules.first { $0.id == uuid }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 9) {
                    Image(nsImage: Self.appIcon).resizable().frame(width: 52, height: 52)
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
                    navRow(.cpu, title: "CPU activity", symbol: "waveform.path.ecg", shortcut: "1")
                    navRow(.service, title: "System service", symbol: "gearshape.2", shortcut: "2")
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
                    navRow(.remembered, title: "Remembered drives", symbol: "bookmark", shortcut: "3")
                    sectionTitle("History").padding(.top, 19)
                    navRow(.log, title: "Action log", symbol: "clock.arrow.circlepath", shortcut: "4")
                }.padding(.horizontal, 10)
            }
            HStack(spacing: 7) {
                Image(systemName: "desktopcomputer")
                let version = ProcessInfo.processInfo.operatingSystemVersion
                let system = "macOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
                let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
                Text(appVersion.map { "\(system) · v\($0)" } ?? system)
            }.font(.caption).foregroundStyle(.white.opacity(0.7)).padding(.horizontal, 22).padding(.vertical, 16)
        }
        .frame(width: 224).frame(maxHeight: .infinity, alignment: .topLeading)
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
        case .serverOff: return "Spotlight off"
        case .unknown: return "Status unknown"
        }
    }

    private func navRow(_ destination: Page, title: String, symbol: String, subtitle: String? = nil,
                        status: IndexingState? = nil, shortcut: KeyEquivalent? = nil) -> some View {
        SidebarRow(title: title, symbol: symbol, subtitle: subtitle, status: status,
                   active: page == destination, shortcut: shortcut) {
            page = destination
        }
    }

    // The bundled icon stays put when LaunchServices has not registered the app yet,
    // as after a direct launch of the executable, where the system hands back a folder.
    private static let appIcon: NSImage = Bundle.main.url(forResource: "AppIcon", withExtension: "icns")
        .flatMap(NSImage.init(contentsOf:)) ?? NSApp.applicationIconImage

    private var loading: some View {
        HStack { ProgressView().controlSize(.small); Text("Reading Spotlight status…") }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if model.showsRefreshProgress || model.snapshot == nil || model.running != nil || model.ruleBusy {
                ProgressView().controlSize(.mini)
            } else {
                Image(systemName: "clock").foregroundStyle(.secondary)
            }
            if let running = model.running {
                Text("\(running.kind.rawValue) · \(running.targetName)…"
                     + (model.progress.map { " (\($0.disk) of \($0.count))" } ?? ""))
            }
            else if model.ruleBusy { Text("Updating remembered drives…") }
            else if let snapshot = model.snapshot { Text("Status checked \(snapshot.date.formatted(date: .omitted, time: .standard))") }
            else { Text("Reading system status…") }
            Spacer()
            Button { Task { await model.refresh(.user) } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                .keyboardShortcut("r").disabled(model.showsRefreshProgress || model.running != nil || model.ruleBusy)
        }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 18).padding(.vertical, 8)
    }
}

/// Hands the latest CPU sample to its content, so only that content re-renders when a
/// sample arrives.
private struct LatestSample<Content: View>: View {
    @ObservedObject var monitor: CPUMonitor
    @ViewBuilder let content: (CPUSample?) -> Content

    var body: some View { content(monitor.history.last) }
}

/// A shape-coded indexing state that stays legible on the dark sidebar and the
/// marigold selection alike: filled for on, a ring for off, a question mark for unknown.
private struct IndexingGlyph: View {
    let state: IndexingState

    var body: some View {
        Group {
            switch state {
            case .enabled: Circle().frame(width: 6, height: 6)
            // With the Spotlight service off (`.serverOff`), nothing indexes the disk either.
            case .disabled, .searchDisabled, .serverOff: Circle().strokeBorder(lineWidth: 1.2).frame(width: 7, height: 7)
            case .unknown: Image(systemName: "questionmark").font(.system(size: 7, weight: .heavy))
            }
        }
        .frame(width: 8)
        .accessibilityHidden(true)
    }
}
