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

    func testAConfirmedChangeWaitsForABackgroundRefreshInsteadOfBeingDropped() async {
        let model = AppModel()
        let refresh = Task { await model.refresh() }
        for _ in 0..<1000 where !model.refreshing { await Task.yield() }
        XCTAssertTrue(model.refreshing, "The background refresh should be running.")

        await model.apply(harmless, remember: false)

        XCTAssertEqual(model.entries.count, 1, "The confirmed change must run, not be dropped.")
        XCTAssertEqual(model.entries.first?.outcome, .failed)
        XCTAssertFalse(model.refreshing)
        await refresh.value
    }
}
