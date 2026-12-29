import Combine
import SpotlightCore
import XCTest
@testable import SpotlightBeGone

@MainActor
final class AppModelTests: XCTestCase {
    // The request has no volume identifier, so it fails while building its
    // arguments: no command runs and no system state changes. The refresh it
    // races only reads status.
    private let harmless = OperationRequest(.stopIndexing, volume: Volume(
        path: "/Volumes/Spotlight Be Gone Test Missing Disk", name: "Missing disk", uuid: nil,
        indexing: .enabled, indexingDetail: "", store: .unknown))

    // A fresh, empty log for each test, so the real action log is never read or written.
    private let log = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
        .appendingPathComponent("Action Log.json")

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: log.deletingLastPathComponent())
        try await super.tearDown()
    }

    func testAConfirmedChangeWaitsForABackgroundRefreshInsteadOfBeingDropped() async {
        let model = AppModel(logURL: log)
        XCTAssertTrue(model.entries.isEmpty)
        let refresh = Task { await model.refresh() }
        for _ in 0..<1000 where !model.refreshing { await Task.yield() }
        XCTAssertTrue(model.refreshing, "The background refresh should be running.")

        await model.apply(harmless, remember: false)

        XCTAssertEqual(model.entries.count, 1, "The confirmed change must run, not be dropped.")
        XCTAssertEqual(model.entries.first?.outcome, .failed)
        XCTAssertFalse(model.refreshing)
        XCTAssertEqual(ActivityLogStore.load(ActivityEntry.self, from: log).count, 1, "The entry is saved to the given log.")
        await refresh.value
    }

    func testAnActionClaimsItsTurnBeforeWaitingForARefresh() async {
        let model = AppModel(logURL: log)
        let refresh = Task { await model.refresh() }
        for _ in 0..<1000 where !model.refreshing { await Task.yield() }
        XCTAssertTrue(model.refreshing, "The background refresh should be running.")

        let action = Task { await model.apply(harmless, remember: false) }
        for _ in 0..<1000 where model.running == nil { await Task.yield() }
        // Claimed while the refresh still runs, so no new refresh can start between
        // the end of the wait and the change.
        XCTAssertNotNil(model.running, "The action should claim its turn at once.")
        XCTAssertTrue(model.refreshing, "The action should claim its turn before the refresh ends.")

        await action.value
        await refresh.value
        XCTAssertNil(model.running)
        XCTAssertEqual(model.entries.count, 1)
    }

    func testABackgroundCheckStaysQuietAndAUserRefreshDuringItReadsAgain() async {
        let model = AppModel(logURL: log)
        var reads = 0
        let counter = model.$snapshot.sink { if $0 != nil { reads += 1 } }
        defer { counter.cancel() }

        let background = Task { await model.refresh() }
        for _ in 0..<1000 where !model.refreshing { await Task.yield() }
        XCTAssertTrue(model.refreshing, "The background check should be running.")
        XCTAssertFalse(model.showsRefreshProgress, "A background check must not flash the footer.")

        // Let the first read start. A request made before that needs no second read.
        for _ in 0..<10 { await Task.yield() }
        XCTAssertEqual(reads, 0, "The first read should still be running.")
        await model.refresh(.user)
        XCTAssertTrue(model.showsRefreshProgress, "The user asked, so progress shows until the second read ends.")

        await background.value
        XCTAssertEqual(reads, 2, "The first read may predate the request, so the status is read once more.")
        XCTAssertFalse(model.refreshing)
        XCTAssertFalse(model.showsRefreshProgress)
    }

    // MARK: Turning off several disks

    /// Stands in for the system: it keeps each disk's state and runs no command.
    private actor FakeSystem {
        private(set) var ran: [String] = []
        private var states: [(name: String, state: IndexingState)]
        private let results: [String: CommandResult]
        /// Reads that still show the state before a change, as macOS sometimes does.
        private var staleReads: Int
        private var gate: CheckedContinuation<Void, Never>?
        private var holds: Bool

        init(_ names: [String], results: [String: CommandResult] = [:], staleReads: Int = 0, holds: Bool = false) {
            states = names.map { ($0, .enabled) }
            self.results = results
            self.staleReads = staleReads
            self.holds = holds
        }

        func run(_ request: OperationRequest) async -> CommandResult {
            ran.append(request.targetName)
            if holds {
                await withCheckedContinuation { gate = $0 }
                holds = false
            }
            if let result = results[request.targetName] { return result }
            if let index = states.firstIndex(where: { $0.name == request.targetName }) { states[index].state = .disabled }
            return CommandResult(status: 0, output: "")
        }

        func release() { gate?.resume(); gate = nil }

        func read() -> Snapshot {
            let stale = staleReads > 0 && !ran.isEmpty
            if stale { staleReads -= 1 }
            return Snapshot(volumes: states.map { AppModelTests.disk($0.name, stale ? .enabled : $0.state) },
                            service: ServiceInfo(runtime: "Running", pid: 1, override: "Enabled", sip: "Enabled", detail: ""),
                            date: Date())
        }
    }

    nonisolated private static func disk(_ name: String, _ state: IndexingState = .enabled,
                                         uuid: String? = "F58D5A71-D4E7-483E-B850-373F8F752411") -> Volume {
        Volume(path: "/Volumes/" + name, name: name, uuid: uuid, indexing: state, indexingDetail: "", store: .present)
    }

    private func model(_ system: FakeSystem) -> AppModel {
        AppModel(logURL: log, run: { await system.run($0) }, readStatus: { await system.read() })
    }

    private func requests(_ names: String...) -> [OperationRequest] {
        names.map { OperationRequest(.stopIndexing, volume: Self.disk($0)) }
    }

    func testSeveralDisksAreTurnedOffInOrderAndLogged() async {
        let system = FakeSystem(["A", "B", "C"], staleReads: 1)
        let model = model(system)
        var running: [String?] = []
        let watcher = model.$running.dropFirst().sink { running.append($0?.targetName) }
        defer { watcher.cancel() }

        await model.turnOff(requests("A", "B", "C"))

        let ran = await system.ran
        XCTAssertEqual(ran, ["A", "B", "C"])
        // The first status read was still old. It is checked again, not called unconfirmed.
        XCTAssertEqual(model.entries.map(\.outcome), [.verified, .verified, .verified])
        XCTAssertEqual(ActivityLogStore.load(ActivityEntry.self, from: log).map(\.request.targetName), ["C", "B", "A"])
        XCTAssertEqual(model.notice?.outcome, .verified)
        XCTAssertEqual(model.notice?.text, "Indexing is off on all 3 disks.")
        XCTAssertEqual(running, ["A", "A", "B", "C", nil], "No gap in which another change could start.")
        XCTAssertNil(model.progress)
    }

    func testCancellingOneRequestLeavesTheRemainingDisksAlone() async {
        let system = FakeSystem(["A", "B", "C"], results: ["B": CommandResult(status: -128, output: "")])
        let model = model(system)
        await model.turnOff(requests("A", "B", "C"))

        let ran = await system.ran
        XCTAssertEqual(ran, ["A", "B"], "No further prompt after a cancel.")
        XCTAssertEqual(model.entries.map(\.outcome), [.cancelled, .verified])
        XCTAssertEqual(model.notice?.outcome, .cancelled)
        XCTAssertEqual(model.notice?.text, "Indexing is confirmed off on 1 of 3 disks. You cancelled, so the app stopped there.")
    }

    func testAFailedDiskDoesNotStopTheOthersAndIsNotHiddenByThem() async {
        let system = FakeSystem(["A", "B"], results: ["A": CommandResult(status: 1, output: "The volume at this path has changed.")])
        let model = model(system)
        await model.turnOff(requests("A", "B"))

        XCTAssertEqual(model.entries.map(\.outcome), [.verified, .failed])
        XCTAssertEqual(model.notice?.outcome, .failed)
        XCTAssertEqual(model.notice?.text, "Indexing is confirmed off on 1 of 2 disks. The log shows what went wrong.")
    }

    func testNothingElseStartsWhileSeveralDisksAreTurnedOff() async {
        let system = FakeSystem(["A", "B"], holds: true)
        let model = model(system)
        let run = Task { await model.turnOff(requests("A", "B")) }
        while await system.ran.isEmpty { await Task.yield() }
        XCTAssertEqual(model.progress?.disk, 1)
        XCTAssertEqual(model.progress?.count, 2)

        await model.apply(harmless, remember: false)
        await model.turnOff(requests("B"))
        await model.refresh(.user)
        XCTAssertFalse(model.refreshing)
        XCTAssertTrue(model.entries.isEmpty)

        await system.release()
        await run.value
        let ran = await system.ran
        XCTAssertEqual(ran, ["A", "B"])
        XCTAssertEqual(model.entries.count, 2)
    }

    func testOnlyIndexedDisksWithAnIdentifierAreOffered() {
        let snapshot = Snapshot(volumes: [Self.disk("On"), Self.disk("Off", .disabled), Self.disk("No ID", uuid: nil),
                                          Self.disk("Unknown", .unknown), Self.disk("Service off", .serverOff)],
                                service: ServiceInfo(runtime: "Running", pid: 1, override: "Enabled", sip: "Enabled", detail: ""),
                                date: Date())
        XCTAssertEqual(AppModel.disksToTurnOff(in: snapshot).map(\.name), ["On"])
        XCTAssertTrue(AppModel.disksToTurnOff(in: nil).isEmpty)
    }
}
