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
    @Published private(set) var rules: [RememberedDrive] = []
    @Published private(set) var ruleBusy = false
    @Published private(set) var ruleError: String?
    @Published private(set) var sweeping: (done: Int, total: Int)?
    private var ruleActionError: String?

    var unloadBlockedBySIP: Bool {
        snapshot?.service.sip == "Enabled" && entries.contains(where: \.unloadDeniedBySIP)
    }

    var busy: Bool { refreshing || running != nil || ruleBusy || sweeping != nil }

    func refresh() async {
        guard !busy else { return }
        refreshing = true
        defer { refreshing = false }
        await refreshState()
    }

    private func refreshState() async {
        async let observed = StatusProbe.read()
        do {
            rules = try await IndexingRules.read()
            ruleError = ruleActionError
        } catch {
            ruleError = [ruleActionError, "Could not read remembered drives. " + error.localizedDescription]
                .compactMap { $0 }.joined(separator: " ")
        }
        snapshot = await observed
    }

    private func recordRuleError(_ error: Error, context: String) {
        let reason = error is CancellationError ? "Administrator approval was cancelled." : error.localizedDescription
        ruleActionError = context + " " + reason
        ruleError = ruleActionError
    }

    func remember(_ volume: Volume) async {
        await changeRule { try await IndexingRules.remember(volume) }
    }

    func forget(_ id: UUID) async {
        await changeRule { try await IndexingRules.forget(id) }
    }

    private func changeRule(_ change: () async throws -> Void) async {
        guard !busy else { return }
        ruleBusy = true
        defer { ruleBusy = false }
        ruleActionError = nil
        do { try await change() }
        catch { recordRuleError(error, context: "Could not update the saved rule.") }
        await refreshState()
    }

    // Turn off indexing on every enabled volume in one pass. Each volume goes
    // through the same guarded, verified path as a single action, so a disk may
    // ask for file access or administrator approval once per session.
    func sweep(_ volumes: [Volume]) async {
        let targets = volumes.filter { $0.indexing == .enabled }
        guard !busy, !targets.isEmpty else { return }
        sweeping = (0, targets.count)
        defer { sweeping = nil }
        for (index, volume) in targets.enumerated() {
            sweeping = (index, targets.count)
            let request = OperationRequest(.stopIndexing, volume: volume)
            let result = await request.run()
            let observed = await StatusProbe.read()
            snapshot = observed
            let outcome = request.outcome(for: result, snapshot: observed)
            let entry = ActivityEntry(request: request, outcome: outcome, result: result)
            entries.insert(entry, at: 0)
            notice = entry
        }
        sweeping = (targets.count, targets.count)
        await refreshState()
    }

    func apply(_ request: OperationRequest, remember: Bool) async {
        guard !busy else { return }
        if request.kind == .unloadService && unloadBlockedBySIP { return }
        running = request
        defer { running = nil }
        ruleActionError = nil
        // Read the authoritative job file again: another app instance may have
        // enrolled the disk since this window's last refresh.
        var removedRule = false
        if request.kind == .startIndexing, let id = request.volume?.uuid.flatMap(UUID.init(uuidString:)) {
            do {
                let saved = try await IndexingRules.read()
                if saved.contains(where: { $0.id == id }) {
                    try await IndexingRules.forget(id)
                    removedRule = true
                }
            } catch {
                recordRuleError(error, context: "Could not clear the rule before turning on indexing.")
                await refreshState()
                return
            }
        }
        let result = await request.run()
        let observed = await StatusProbe.read()
        snapshot = observed
        let outcome = request.outcome(for: result, snapshot: observed)
        let entry = ActivityEntry(request: request, outcome: outcome, result: result)
        entries.insert(entry, at: 0)
        notice = entry
        if remember, request.kind == .stopIndexing, outcome == .verified, let volume = request.volume {
            do { try await IndexingRules.remember(volume) }
            catch { recordRuleError(error, context: "Indexing was turned off, but the rule could not be saved.") }
            await refreshState()
        } else if removedRule {
            if outcome != .verified { ruleActionError = "The saved rule was removed. Turning indexing on was not verified." }
            await refreshState()
        } else {
            ruleError = nil
        }
    }
}
