import AppKit
import ServiceManagement
import SpotlightCore
import SwiftUI

extension RememberedDrive {
    var ruleStatus: String {
        if let issue { return issue }
        if requiresApproval { return "Approval required. Allow the background item in Login Items to activate this rule." }
        if let status = lastExitStatus, status != 0 {
            let reason: String
            switch status {
            case 65: reason = "macOS could not list the disks."
            case 66: reason = "Multiple mounted volumes share this drive ID."
            case 67: reason = "The volume or its mount point is unsupported."
            case 68: reason = "The drive changed during the last check."
            case 69: reason = "Spotlight did not report a readable indexing setting."
            case 73: reason = "Spotlight did not confirm that indexing was turned off."
            case 74: reason = "macOS declined the indexing change."
            case 77: reason = "macOS denied the background check access to this drive."
            default: reason = "Last run failed (exit \(status))."
            }
            return (loaded ? "Rule loaded. " : "Rule not loaded. ") + reason
        }
        guard loaded else { return "Rule not loaded" }
        return lastExitStatus == 0 ? "Rule loaded · Last check succeeded" : "Rule loaded · Waiting for the first check"
    }
}

struct RememberedDrivesView: View {
    let rules: [RememberedDrive]
    let volumes: [Volume]?
    let error: String?
    let busy: Bool
    let forget: (RememberedDrive) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            PageHeader(symbol: "bookmark", title: "Remembered drives",
                       subtitle: "These rules keep indexing off after a restart or reconnect, even while Spotlight Be Gone is closed.")
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.callout).textSelection(.enabled)
            }
            if rules.isEmpty {
                if error == nil {
                    if volumes == nil {
                        ProgressView("Reading remembered drives…").controlSize(.small)
                    } else {
                        ContentUnavailableView("No remembered drives", systemImage: "bookmark",
                                               description: Text("Select a volume and choose Turn off indexing. If indexing is already off, choose Keep indexing off."))
                            .frame(maxWidth: .infinity, minHeight: 180)
                    }
                }
            } else {
                ActionGroup(title: "Saved rules") {
                    ForEach(rules, id: \.id) { rule in
                        let matches = volumes?.filter { $0.uuid.flatMap(UUID.init(uuidString:)) == rule.id }
                        if rule.id != rules.first?.id { Divider() }
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(verbatim: rule.name).font(.headline)
                                Text(connection(for: matches)).font(.callout).foregroundStyle(.secondary)
                                Label {
                                    Text(rule.ruleStatus).foregroundStyle(.secondary)
                                } icon: {
                                    Image(systemName: statusSymbol(for: rule))
                                        .foregroundStyle(needsAttention(rule) ? Color.orange : Color.secondary)
                                }
                                .font(.caption)
                                if rule.requiresApproval {
                                    Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                                        .buttonStyle(.link).font(.caption)
                                } else if rule.issue == nil, [69, 74, 77].contains(rule.lastExitStatus ?? 0),
                                          let matches, matches.count == 1, let disk = matches.first,
                                          (disk.path as NSString).deletingLastPathComponent == "/Volumes" {
                                    if rule.usesDriveMonitor {
                                        DriveAccessRecovery(id: rule.id, diskName: disk.name, path: disk.path, busy: busy)
                                            .id(disk.path)
                                    } else {
                                        Text("To use the drive monitor, forget this older rule and choose Keep indexing off for the drive again.")
                                            .font(.caption).foregroundStyle(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                                Text(verbatim: rule.id.uuidString)
                                    .font(.system(.caption2, design: .monospaced)).foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                            Spacer(minLength: 0)
                            Button("Forget…") { forget(rule) }
                                .accessibilityLabel("Forget rule for \(rule.name), drive ID \(rule.id.uuidString.prefix(8))")
                                .disabled(busy)
                        }.padding(14)
                    }
                }
            }
        }
    }

    private func connection(for matches: [Volume]?) -> String {
        guard let matches else { return "Checking connection…" }
        if matches.count > 1 { return "\(matches.count) connected volumes share this ID" }
        return matches.first.map { "Connected · \($0.path)" } ?? "Disconnected"
    }

    private func statusSymbol(for rule: RememberedDrive) -> String {
        if needsAttention(rule) { return "exclamationmark.triangle" }
        return rule.lastExitStatus == nil ? "clock" : "checkmark.circle"
    }

    private func needsAttention(_ rule: RememberedDrive) -> Bool {
        rule.issue != nil || rule.requiresApproval || !rule.loaded || (rule.lastExitStatus ?? 0) != 0
    }
}

private struct DriveAccessRecovery: View {
    let id: UUID
    let diskName: String
    let path: String
    let busy: Bool

    @State private var eligible = false
    @State private var opening = false
    @State private var feedback: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if eligible {
                Button("Request drive access…") { Task { await requestAccess() } }
                    .accessibilityLabel("Request drive access for \(diskName)")
                    .disabled(busy || opening)
                if let feedback {
                    Text(feedback).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                DisclosureGroup("If removable-drive access still fails") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Full Disk Access gives Spotlight Drive Monitor access to protected files across your Mac. To grant it, reveal the installed monitor in Finder and add it to Full Disk Access in System Settings.")
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Show monitor in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([IndexingRules.driveMonitorURL])
                        }
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                            Link("Open Full Disk Access…", destination: url)
                        }
                    }
                    .buttonStyle(.link)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
                }
                .font(.caption)
            }
        }
        .task {
            let path = path
            let id = id
            let external = await Task.detached(priority: .utility) {
                let keys: Set<URLResourceKey> = [.volumeUUIDStringKey, .volumeIsLocalKey, .volumeIsInternalKey,
                                                  .volumeIsRemovableKey, .volumeIsEjectableKey]
                let values = try? URL(fileURLWithPath: path, isDirectory: true).resourceValues(forKeys: keys)
                guard let values, values.volumeIsLocal == true,
                      values.volumeUUIDString.flatMap(UUID.init(uuidString:)) == id else { return false }
                return values.volumeIsRemovable == true || values.volumeIsEjectable == true || values.volumeIsInternal == false
            }.value
            if !Task.isCancelled { eligible = external }
        }
    }

    @MainActor
    private func requestAccess() async {
        guard eligible, !busy, !opening else { return }
        opening = true
        defer { opening = false }
        do {
            try await IndexingRules.requestDriveAccess(id)
            feedback = "Spotlight Drive Monitor opened. If macOS asks, allow removable-drive access. The rule retries at its next scheduled check."
        } catch {
            feedback = "Could not open Spotlight Drive Monitor. " + error.localizedDescription
        }
    }
}

struct RuleConfirmation: View {
    let name: String
    let uuid: String?
    let forgetting: Bool
    let busy: Bool
    let cancel: () -> Void
    let apply: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: forgetting ? "bookmark.slash" : "bookmark")
                .font(.largeTitle).foregroundStyle(Color.leaf)
            Text(forgetting ? "Forget this drive?" : "Keep indexing off?")
                .font(.title2.bold())
            Text(verbatim: name).font(.headline)
            if let uuid {
                Text(verbatim: uuid).font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary).textSelection(.enabled)
            }
            Text(forgetting
                 ? "Remove the saved rule for this drive. Its current indexing setting stays in place."
                 : "Save a rule that keeps indexing off after restart or reconnect, even while Spotlight Be Gone is closed.")
                .fixedSize(horizontal: false, vertical: true)
            Text(forgetting
                 ? "macOS requires administrator approval to remove the rule."
                 : "Approve the rule once as an administrator. Future checks run automatically.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                Button(forgetting ? "Forget drive" : "Keep indexing off", action: apply)
                    .buttonStyle(.borderedProminent).tint(.leaf)
                    .disabled(busy)
            }
        }.padding(24).frame(width: 440)
    }
}
