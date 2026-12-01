import SwiftUI
import SpotlightCore

struct ActivityEntry: Identifiable {
    let id = UUID()
    let date = Date()
    let request: OperationRequest
    let outcome: OperationOutcome
    let result: CommandResult

    var unloadDeniedBySIP: Bool {
        guard request.kind == .unloadService, outcome == .failed else { return false }
        return result.output.localizedCaseInsensitiveContains("operation not permitted while system integrity protection is engaged")
    }

    var explanation: String {
        switch outcome {
        case .verified: return "The refreshed system state matches this change."
        case .requested: return "macOS accepted the rebuild request. Progress continues in the background."
        case .unconfirmed: return "The command finished, but the refreshed state could not confirm the change."
        case .failed where unloadDeniedBySIP:
            return "System Integrity Protection blocked unloading the Spotlight service. To stop indexing a disk, select it under Volumes and choose Turn off indexing."
        case .failed where request.volume != nil && result.output.localizedCaseInsensitiveContains("could not resolve path"):
            return "macOS could not access this disk. Check that it is mounted and allow Spotlight Be Gone access to removable storage in System Settings, then retry."
        case .failed: return result.output.isEmpty ? "The command exited with status \(result.status)." : result.output
        case .cancelled: return "The authorization prompt was cancelled."
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var snapshot: Snapshot?
    @Published private(set) var refreshing = false
    @Published private(set) var running: OperationRequest?
    @Published private(set) var entries: [ActivityEntry] = []
    @Published var notice: ActivityEntry?

    var unloadBlockedBySIP: Bool {
        snapshot?.service.sip == "Enabled" && entries.contains(where: \.unloadDeniedBySIP)
    }

    func refresh() async {
        guard !refreshing, running == nil else { return }
        refreshing = true
        defer { refreshing = false }
        snapshot = await StatusProbe.read()
    }

    func apply(_ request: OperationRequest) async {
        guard running == nil, !refreshing else { return }
        if request.kind == .unloadService && unloadBlockedBySIP { return }
        running = request
        defer { running = nil }
        let result = await request.run()
        let observed = await StatusProbe.read()
        snapshot = observed
        let entry = ActivityEntry(request: request, outcome: request.outcome(for: result, snapshot: observed), result: result)
        entries.insert(entry, at: 0)
        notice = entry
    }
}
