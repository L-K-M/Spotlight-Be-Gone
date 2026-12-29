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

    // The saved rule is offered only where the monitor could find the disk again.
    private var offersRule: Bool {
        request.kind == .stopIndexing && !managed && request.volume.map(IndexingRules.canRemember) == true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "lock.shield").font(.largeTitle).foregroundStyle(Color.leaf)
            Text(request.kind.rawValue + "?").font(.title2.bold())
            Text(request.kind.explanation).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                Text(request.targetName).font(.headline)
                if request.kind == .eraseIndex {
                    Text("Index size on disk · " + (request.indexSize?.displayText ?? "Not measured"))
                        .font(.callout.weight(.medium))
                    if case .measured = request.indexSize {
                        Text(request.indexSize?.detail ?? "").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text(request.preview).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
            if offersRule {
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
                    apply(offersRule && remember)
                }
                    .buttonStyle(.borderedProminent).tint(request.kind.destructive ? .red : .leaf)
                    .disabled(busy)
            }
        }.padding(24).frame(width: 440)
    }
}

struct TurnOffConfirmation: View {
    let requests: [OperationRequest]
    let busy: Bool
    let cancel: () -> Void
    let apply: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "lock.shield").font(.largeTitle).foregroundStyle(Color.leaf)
            Text("Turn off indexing on \(requests.count) disks?").font(.title2.bold())
            Text("Stop updating the file index on these disks. Finder and apps that use Spotlight may return incomplete results.")
                .fixedSize(horizontal: false, vertical: true)
            // Keep the buttons on screen on a Mac with many disks. The height cuts a row in
            // half, which shows that the list goes on.
            Group {
                if requests.count > 4 { ScrollView { commands }.frame(height: 238) } else { commands }
            }
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
            Text("The disks are changed one after the other, and macOS may ask for access or an administrator for each. If you cancel a request, the remaining disks stay as they are. To keep a disk off after a restart or reconnect, choose Keep off… on its page afterwards.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                Button("Turn off on \(requests.count) disks", action: apply)
                    .buttonStyle(.borderedProminent).tint(.leaf).disabled(busy)
            }
        }.padding(24).frame(width: 440)
    }

    private var commands: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(requests) { request in
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: request.targetName).font(.headline)
                    Text(verbatim: request.preview).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct LogView: View {
    let entries: [ActivityEntry]
    /// Built when the user copies it, so it holds the latest status and sample.
    let report: () -> String
    @State private var copied = false

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copied = true
    }

    // Entries survive relaunches, so an older one needs its day as well as its time.
    private static func timestamp(_ date: Date) -> String {
        Calendar.current.isDateInToday(date)
            ? date.formatted(date: .omitted, time: .standard)
            : date.formatted(date: .abbreviated, time: .shortened)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            PageHeader(symbol: "clock.arrow.circlepath", title: "Action log",
                       subtitle: "The last \(ActivityLogStore.limit) changes on this Mac, newest first.")
            HStack(spacing: 10) {
                Button { copy(report()) } label: {
                    Label("Copy diagnostic report", systemImage: "doc.on.doc")
                }
                .help("Copy the current status as text for a bug report. Volume identifiers are not included.")
                if !entries.isEmpty {
                    Button { copy(ActivityEntry.text(for: entries)) } label: {
                        Label("Copy log", systemImage: "list.bullet.clipboard")
                    }
                    .help("Copy every entry below with its command and result as text.")
                }
                if copied { Text("Copied").foregroundStyle(.secondary) }
            }
            .task(id: copied) {
                guard copied else { return }
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { copied = false }
            }
            if entries.isEmpty {
                ContentUnavailableView("No actions yet", systemImage: "list.bullet.rectangle",
                                       description: Text("Volume and service changes will appear here."))
                    .frame(maxWidth: .infinity, minHeight: 230)
            }
            ForEach(entries) { entry in
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Label {
                            Text(entry.outcome.rawValue)
                        } icon: {
                            Image(systemName: entry.outcome.symbol).foregroundStyle(entry.outcome.color)
                        }
                        .font(.callout.weight(.semibold))
                        Spacer()
                        Text(Self.timestamp(entry.date)).font(.caption).foregroundStyle(.secondary)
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
