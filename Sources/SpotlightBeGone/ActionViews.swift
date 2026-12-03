import AppKit
import SwiftUI
import SpotlightCore

extension OperationOutcome {
    var color: Color {
        switch self {
        case .verified, .requested: return .leaf
        case .failed: return .red
        case .unconfirmed: return .orange
        case .cancelled: return .secondary
        }
    }
    var symbol: String {
        switch self {
        case .verified: return "checkmark.circle"
        case .requested: return "arrow.triangle.2.circlepath"
        case .failed: return "exclamationmark.octagon"
        case .unconfirmed: return "questionmark.circle"
        case .cancelled: return "minus.circle"
        }
    }
}

struct ConfirmView: View {
    let request: OperationRequest
    let managed: Bool
    let busy: Bool
    let cancel: () -> Void
    let apply: (Bool) -> Void
    @State private var remember = true

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "lock.shield").font(.largeTitle).foregroundStyle(Color.leaf)
            Text(request.kind.rawValue + "?").font(.title2.bold())
            Text(request.kind.explanation).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                Text(request.targetName).font(.headline)
                if request.kind == .eraseIndex {
                    Text("Index size on disk · " + (request.indexSize?.displayText ?? "Measurement pending"))
                        .font(.callout.weight(.medium))
                    if case .measured = request.indexSize {
                        Text(request.indexSize?.detail ?? "").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text(request.preview).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
            if request.kind == .stopIndexing && !managed && request.volume != nil {
                VStack(alignment: .leading, spacing: 5) {
                    Toggle("Keep indexing off after restart or reconnect", isOn: $remember)
                        .toggleStyle(.checkbox)
                    if remember {
                        Text("Approve the rule once as an administrator. It also runs while Spotlight Be Gone is closed.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else if request.kind == .startIndexing && managed {
                Label("Turning indexing on removes this drive’s saved rule.", systemImage: "bookmark.slash")
                    .font(.callout)
            } else if request.kind == .stopIndexing && managed {
                Label("This drive already has a rule to keep indexing off.", systemImage: "bookmark")
                    .font(.callout)
            }
            Text(request.volume.map { $0.path != "/" } == true
                 ? "Choose the disk in the macOS access panel. If authentication is required, Spotlight Be Gone will show sudo’s password or smart-card prompt."
                 : "macOS handles administrator authorization.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                Button(request.kind.rawValue) {
                    apply(request.kind == .stopIndexing && request.volume != nil && !managed && remember)
                }
                    .buttonStyle(.borderedProminent).tint(request.kind.destructive ? .red : .leaf)
                    .disabled(busy)
            }
        }.padding(24).frame(width: 440)
    }
}

struct SweepConfirmView: View {
    let volumes: [Volume]
    let busy: Bool
    let cancel: () -> Void
    let apply: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "ladybug.fill").font(.largeTitle).foregroundStyle(.red)
            Text("Turn off indexing on all \(volumes.count) volumes?").font(.title2.bold())
            Text("Each volume gets its own guarded, verified \u{201C}mdutil -i off\u{201D}. Finder and apps that use Spotlight may return incomplete results on these disks.")
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(volumes) { volume in
                    Label(volume.name, systemImage: volume.path == "/" ? "internaldrive" : "externaldrive")
                        .font(.callout)
                }
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
            Text("A non-startup disk may ask for file access and administrator approval once per session. Every volume is logged and verified in the action log.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                Button("Turn off all") {
                    apply()
                }
                .buttonStyle(.borderedProminent).tint(.red)
                .disabled(busy)
            }
        }.padding(24).frame(width: 440)
    }
}

struct LogView: View {
    let entries: [ActivityEntry]

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            PageHeader(symbol: "clock.arrow.circlepath", title: "Action log", subtitle: "Commands and results from this session.")
            if entries.isEmpty {
                ContentUnavailableView("No actions yet", systemImage: "list.bullet.rectangle",
                                       description: Text("Volume and service changes will appear here."))
                    .frame(maxWidth: .infinity, minHeight: 230)
            }
            ForEach(entries) { entry in
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Label(entry.outcome.rawValue, systemImage: entry.outcome.symbol)
                            .font(.callout.weight(.semibold)).foregroundStyle(entry.outcome.color)
                        Spacer()
                        Text(entry.date, style: .time).font(.caption).foregroundStyle(.secondary)
                    }
                    Text("\(entry.request.kind.rawValue) · \(entry.request.targetName)").font(.headline)
                    Text(entry.explanation).font(.callout).textSelection(.enabled)
                    DisclosureGroup("Command details") {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(entry.request.preview)
                            Text("Exit status  \(entry.result.status)")
                            if !entry.result.output.isEmpty { Text(entry.result.output) }
                        }.font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 5)
                    }.font(.caption)
                }.padding(16).background(Color.cardFill, in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }
}
