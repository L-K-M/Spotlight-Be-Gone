import XCTest
@testable import SpotlightCore

@MainActor
final class IndexSizeCacheTests: XCTestCase {
    /// Returns scripted readings and records each call, without running du or sudo.
    private actor FakeProbe {
        private(set) var calls: [Bool] = []
        private var replies: [IndexSizeReading]
        private var waiting: [CheckedContinuation<Void, Never>] = []
        private var holds = false

        init(_ replies: [IndexSizeReading]) { self.replies = replies }

        /// While held, each call waits until `release()` lets the oldest one finish.
        func hold() { holds = true }
        func release() { if !waiting.isEmpty { waiting.removeFirst().resume() } }

        func measure(authorized: Bool) async -> IndexSizeReading {
            calls.append(authorized)
            if holds { await withCheckedContinuation { waiting.append($0) } }
            return replies.isEmpty ? .unavailable("No scripted reply.") : replies.removeFirst()
        }
    }

    private let size = IndexSizeReading.measured(bytes: 4096, at: Date(timeIntervalSince1970: 1))

    private func disk(store: StoreState = .present) -> Volume {
        Volume(path: "/Volumes/Test", name: "Test", uuid: "F58D5A71-D4E7-483E-B850-373F8F752411",
               indexing: .disabled, indexingDetail: "", store: store)
    }

    private func cache(_ probe: FakeProbe) -> IndexSizeCache {
        IndexSizeCache { _, authorized in await probe.measure(authorized: authorized) }
    }

    func testOnlyARemoveOrRebuildThatRanOutdatesReadings() {
        for kind in [OperationKind.eraseIndex, .rebuildIndex] {
            for outcome in [OperationOutcome.verified, .requested, .unconfirmed] {
                XCTAssertTrue(IndexSizeCache.changeOutdatesReadings(kind, outcome: outcome), "\(kind) \(outcome)")
            }
            // A failed attempt must not throw away a size measured as administrator.
            for outcome in [OperationOutcome.failed, .cancelled] {
                XCTAssertFalse(IndexSizeCache.changeOutdatesReadings(kind, outcome: outcome), "\(kind) \(outcome)")
            }
        }
        let others: [OperationKind] = [.stopIndexing, .startIndexing, .stopSearching, .unloadService,
                                       .loadService, .disableService, .enableService]
        for kind in others {
            XCTAssertFalse(IndexSizeCache.changeOutdatesReadings(kind, outcome: .verified), "\(kind)")
        }
    }

    func testNothingIsMeasuredUntilAskedAndTheReadingIsKept() async {
        let probe = FakeProbe([.needsAccess, size])
        let sizes = cache(probe)
        XCTAssertNil(sizes.reading(for: disk()))
        XCTAssertFalse(sizes.isMeasuring(disk()))
        let before = await probe.calls
        XCTAssertEqual(before, [], "Reading the cache must not start a scan.")

        await sizes.measure(disk())
        XCTAssertEqual(sizes.reading(for: disk()), .needsAccess)
        await sizes.measure(disk(), as: .administrator)
        XCTAssertEqual(sizes.reading(for: disk()), size)
        let calls = await probe.calls
        XCTAssertEqual(calls, [false, true])
    }

    func testADiskWithoutAnIndexNeedsNoMeasurement() async {
        let probe = FakeProbe([size])
        let sizes = cache(probe)
        XCTAssertEqual(sizes.reading(for: disk(store: .absent)), .absent)
        let calls = await probe.calls
        XCTAssertEqual(calls, [])
    }

    func testAReadingAppliesOnlyToTheIndexStateItWasMadeIn() async {
        let probe = FakeProbe([size])
        let sizes = cache(probe)
        await sizes.measure(disk(store: .present))
        XCTAssertEqual(sizes.reading(for: disk(store: .present)), size)
        XCTAssertNil(sizes.reading(for: disk(store: .unknown)))
        XCTAssertEqual(sizes.reading(for: disk(store: .absent)), .absent)
    }

    func testARebuiltIndexIsMeasuredAgainAlthoughItsStoreStaysPresent() async {
        let rebuilt = IndexSizeReading.measured(bytes: 512, at: Date(timeIntervalSince1970: 2))
        let other = Volume(path: "/Volumes/Other", name: "Other", uuid: nil, indexing: .enabled,
                           indexingDetail: "", store: .present)
        let probe = FakeProbe([size, size, rebuilt])
        let sizes = cache(probe)
        await sizes.measure(disk(), as: .administrator)
        await sizes.measure(other)
        sizes.discardReadings(for: disk(store: .absent))  // any store state names the same volume
        XCTAssertNil(sizes.reading(for: disk()))
        XCTAssertEqual(sizes.reading(for: other), size)
        await sizes.measure(disk())
        XCTAssertEqual(sizes.reading(for: disk()), rebuilt)
    }

    func testAMeasurementRunningDuringARebuildIsNotPublished() async {
        let probe = FakeProbe([size])
        await probe.hold()
        let sizes = cache(probe)
        let before = Task { await sizes.measure(disk()) }
        while await probe.calls.isEmpty { await Task.yield() }
        sizes.discardReadings(for: disk())
        await probe.release()
        await before.value
        XCTAssertFalse(sizes.isMeasuring(disk()))
        XCTAssertNil(sizes.reading(for: disk()), "A size read before the rebuild finished must not appear.")
    }

    func testProgressShowsUntilTheMeasurementEnds() async {
        let probe = FakeProbe([size])
        await probe.hold()
        let sizes = cache(probe)
        let measurement = Task { await sizes.measure(disk()) }
        while await probe.calls.isEmpty { await Task.yield() }
        XCTAssertTrue(sizes.isMeasuring(disk()))
        XCTAssertNil(sizes.reading(for: disk()))
        await probe.release()
        await measurement.value
        XCTAssertFalse(sizes.isMeasuring(disk()))
        XCTAssertEqual(sizes.reading(for: disk()), size)
    }

    func testANewerMeasurementOwnsTheResult() async {
        let probe = FakeProbe([.needsAccess, size])
        await probe.hold()
        let sizes = cache(probe)
        let stale = Task { await sizes.measure(disk()) }
        while await probe.calls.isEmpty { await Task.yield() }
        let newer = Task { await sizes.measure(disk(), as: .administrator) }
        while await probe.calls.count < 2 { await Task.yield() }
        await probe.release()                         // the first reply is .needsAccess
        await stale.value
        XCTAssertNil(sizes.reading(for: disk()), "The stale reply must not be shown.")
        await probe.release()
        await newer.value
        XCTAssertEqual(sizes.reading(for: disk()), size)
    }
}
