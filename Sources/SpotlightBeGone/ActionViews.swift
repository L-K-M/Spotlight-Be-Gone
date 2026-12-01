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
    let busy: Bool
    let cancel: () -> Void
    let apply: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "lock.shield").font(.largeTitle).foregroundStyle(Color.leaf)
            Text(request.kind.rawValue + "?").font(.title2.bold())
            Text(request.kind.explanation).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                Text(request.targetName).font(.headline)
                Text(request.preview).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
            Text("macOS handles administrator authorization.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                Button(request.kind.rawValue, action: apply)
                    .buttonStyle(.borderedProminent).tint(request.kind.destructive ? .red : .leaf)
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
                    if let command = entry.terminalRecoveryCommand {
                        TerminalRecoveryView(command: command)
                    }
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

private struct TerminalRecoveryView: View {
    let command: String
    @State private var copyFeedback: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Retry in Terminal", systemImage: "terminal").font(.headline)
            Text("Check that the disk is mounted in Finder. To retry this action, copy the command, paste it in Terminal, and press Return. The command checks the disk’s identity first.")
            Text("For a removable disk, allow Terminal access if macOS asks. When the command finishes, click Refresh in Spotlight Be Gone to check the disk’s status.")
            Link("Manage removable-storage access in macOS",
                 destination: URL(string: "https://support.apple.com/guide/mac-help/mchl6f613f75/mac")!)
                .font(.caption)
            HStack {
                Button("Copy Terminal command") {
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    let copied = pasteboard.setString(command, forType: .string)
                    copyFeedback = copied ? "Copied" : "Copy failed. Select the command below to copy it."
                }
                if let copyFeedback {
                    Text(copyFeedback).font(.caption).foregroundStyle(.secondary)
                }
            }
            DisclosureGroup("Show Terminal command") {
                Text(verbatim: command)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 5)
            }.font(.caption)
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
    }
}
