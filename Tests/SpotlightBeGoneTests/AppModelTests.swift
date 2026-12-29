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
}
