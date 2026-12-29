import SwiftUI
import SpotlightCore

struct ActivityEntry: Identifiable, Codable {
    let id = UUID()
    let date: Date
    let request: OperationRequest
    let outcome: OperationOutcome
    let result: CommandResult

    // `id` only tells rows apart on screen and is not saved. `date` must not have
    // an initial value: the synthesized decoder cannot overwrite a `let` that has
    // one, so a restored entry would show the launch time instead.
    private enum CodingKeys: String, CodingKey { case date, request, outcome, result }

    init(date: Date = Date(), request: OperationRequest, outcome: OperationOutcome, result: CommandResult) {
        self.date = date
        self.request = request
        self.outcome = outcome
        self.result = result
    }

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

    /// The entries as plain text for the clipboard, in the order given.
    static func text(for entries: [ActivityEntry]) -> String {
        entries.map { entry in
            var lines = ["\(entry.date.formatted(date: .abbreviated, time: .standard)) · \(entry.request.kind.rawValue)"
                         + " · \(entry.request.targetName) · \(entry.outcome.rawValue)",
                         "  Command: \(entry.request.preview)",
                         "  Exit status: \(entry.result.status)",
                         "  \(entry.explanation)"]
            // A failure's explanation is often the output itself.
            if !entry.result.output.isEmpty, entry.result.output != entry.explanation {
                lines.append("  Output: \(entry.result.output)")
            }
            return lines.joined(separator: "\n")
        }.joined(separator: "\n\n") + "\n"
    }
}

/// What the result banner says once a change, or a run of changes, has finished.
struct ResultNotice: Identifiable {
    let id = UUID()
    let outcome: OperationOutcome
    let text: String

    init(_ entry: ActivityEntry) {
        outcome = entry.outcome
        text = "\(entry.request.kind.rawValue) · \(entry.request.targetName) · \(entry.outcome.rawValue)"
    }

    /// `outcomes` has one result for each disk that was tried, out of `count`. Only a
    /// verified disk counts as off, and one problem is not hidden by later successes.
    init(turningOff count: Int, outcomes: [OperationOutcome]) {
        let problem = [OperationOutcome.failed, .unconfirmed].first(where: outcomes.contains)
        let cancelled = outcomes.contains(.cancelled)
        outcome = problem ?? (cancelled ? .cancelled : .verified)

        let off = outcomes.filter { $0 == .verified }.count
        var sentences = [off == count ? "Indexing is off on all \(count) disks."
                                      : "Indexing is confirmed off on \(off) of \(count) disks."]
        if cancelled { sentences.append("You cancelled, so the app stopped there.") }
        if problem != nil { sentences.append("The log shows what went wrong.") }
        text = sentences.joined(separator: " ")
    }
}

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var snapshot: Snapshot?
    @Published private(set) var refreshing = false
    /// True only while a refresh the user asked for is pending or running. The
    /// periodic background refresh stays quiet so the footer does not flicker.
    @Published private(set) var showsRefreshProgress = false
    private var refreshRequestedDuringRefresh = false
    /// The change in progress. It stays set for a whole run over several disks, so no
    /// other change and no refresh can start between two of them.
    @Published private(set) var running: OperationRequest?
    /// Which disk of how many, while indexing is turned off on several.
    @Published private(set) var progress: (disk: Int, count: Int)?
    @Published private(set) var entries: [ActivityEntry]
    @Published var notice: ResultNotice?
    @Published private(set) var rules: [RememberedDrive] = []
    @Published private(set) var ruleBusy = false
    @Published private(set) var ruleError: String?
    private var ruleActionError: String?
    // A confirmed action waits for a refresh that is already reading the system, so
    // the refresh cannot publish a pre-action snapshot over the action's own result.
    private var refreshInFlight: Task<Void, Never>?
    private let logURL: URL
    private let run: @Sendable (OperationRequest) async -> CommandResult
    private let readStatus: @Sendable () async -> Snapshot

    /// Tests pass a temporary file so they never read or write the real action log, and
    /// can stand in for the system so that no command runs.
    init(logURL: URL = ActivityLogStore.defaultURL,
         run: @escaping @Sendable (OperationRequest) async -> CommandResult = { await $0.run() },
         readStatus: @escaping @Sendable () async -> Snapshot = { await StatusProbe.read() }) {
        self.logURL = logURL
        self.run = run
        self.readStatus = readStatus
        entries = ActivityLogStore.load(ActivityEntry.self, from: logURL)
    }

    var unloadBlockedBySIP: Bool {
        snapshot?.service.sip == "Enabled" && entries.contains(where: \.unloadDeniedBySIP)
    }

    enum RefreshTrigger { case automatic, user }

    func refresh(_ trigger: RefreshTrigger = .automatic) async {
        guard running == nil, !ruleBusy else { return }
        if refreshInFlight != nil {
            // A background refresh may have read the system before the user asked.
            // Read once more when it finishes, and show progress until then.
            if trigger == .user {
                showsRefreshProgress = true
                refreshRequestedDuringRefresh = true
            }
            return
        }
        refreshing = true
        showsRefreshProgress = trigger == .user
        // Clear the state in the same main-actor step that ends the loop. Cleared
        // after `await task.value` instead, a refresh the user asks for in between
        // would see one in flight, ask for another read, and be dropped.
        let task = Task {
            repeat {
                refreshRequestedDuringRefresh = false
                await refreshState()
            } while refreshRequestedDuringRefresh
            refreshInFlight = nil
            refreshing = false
            showsRefreshProgress = false
        }
        refreshInFlight = task
        await task.value
    }

    // Callers claim `running` or `ruleBusy` first. That keeps a new refresh from
    // starting between the end of this wait and the change itself.
    private func waitForRefresh() async {
        if let pending = refreshInFlight { await pending.value }
    }

    private func refreshState() async {
        async let observed = readStatus()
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
        guard running == nil, !ruleBusy else { return }
        ruleBusy = true
        defer { ruleBusy = false }
        await waitForRefresh()
        ruleActionError = nil
        do { try await change() }
        catch { recordRuleError(error, context: "Could not update the saved rule.") }
        await refreshState()
    }

    /// The disks a run can turn off: indexing is on, and macOS supplied the identifier
    /// that every change needs to verify its target.
    static func disksToTurnOff(in snapshot: Snapshot?) -> [Volume] {
        snapshot?.volumes.filter { $0.indexing == .enabled && $0.uuid != nil } ?? []
    }

    /// Turns indexing off on several disks, one after the other, each through the same
    /// guarded and verified path as a single change. A cancelled request ends the run:
    /// the user must not have to dismiss a prompt for every remaining disk.
    func turnOff(_ requests: [OperationRequest]) async {
        assert(requests.allSatisfy { $0.kind == .stopIndexing })
        guard running == nil, !ruleBusy, let first = requests.first else { return }
        running = first
        progress = (1, requests.count)
        defer {
            running = nil
            progress = nil
        }
        await waitForRefresh()
        ruleActionError = nil
        ruleError = nil

        var outcomes: [OperationOutcome] = []
        for request in requests {
            running = request
            progress = (outcomes.count + 1, requests.count)
            outcomes.append(await perform(request).outcome)
            if outcomes.last == .cancelled { break }
        }
        notice = ResultNotice(turningOff: requests.count, outcomes: outcomes)
    }

    /// Runs one confirmed change, checks the result against the system and logs it.
    private func perform(_ request: OperationRequest) async -> ActivityEntry {
        let result = await run(request)
        let observed = await SettlingRead.snapshot(until: { request.outcome(for: result, snapshot: $0) != .unconfirmed },
                                                   read: readStatus)
        snapshot = observed
        let entry = ActivityEntry(request: request, outcome: request.outcome(for: result, snapshot: observed), result: result)
        entries.insert(entry, at: 0)
        // The in-memory log still covers this session if the file cannot be written.
        try? ActivityLogStore.save(entries, to: logURL)
        return entry
    }

    func apply(_ request: OperationRequest, remember: Bool) async {
        guard running == nil, !ruleBusy else { return }
        if request.kind == .unloadService && unloadBlockedBySIP { return }
        running = request
        defer { running = nil }
        await waitForRefresh()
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
        let entry = await perform(request)
        notice = ResultNotice(entry)
        let outcome = entry.outcome
        switch request.rememberFollowUp(requested: remember, outcome: outcome) {
        case .install:
            if let volume = request.volume {
                do { try await IndexingRules.remember(volume) }
                catch { recordRuleError(error, context: "Indexing was turned off, but the rule could not be saved.") }
            }
            await refreshState()
        case .skipped(let reason):
            // The user asked to remember this drive. Never drop that silently.
            ruleActionError = reason
            ruleError = reason
        case .none where removedRule:
            if outcome != .verified { ruleActionError = "The saved rule was removed. Turning indexing on was not verified." }
            await refreshState()
        case .none:
            ruleError = nil
        }
    }
}
