import XCTest
@testable import SpotlightCore

final class SettlingReadTests: XCTestCase {
    // The reads run one after another; only Swift 6's concurrency checking needs this.
    private final class Counter: @unchecked Sendable {
        var value = 0
    }

    private static func snapshot(_ indexing: IndexingState) -> Snapshot {
        let volume = Volume(path: "/Volumes/Test", name: "Test", uuid: "F58D5A71-D4E7-483E-B850-373F8F752411",
                            indexing: indexing, indexingDetail: "", store: .present)
        return Snapshot(volumes: [volume], service: ServiceInfo(runtime: "Running", pid: nil, override: "System default",
                                                                 sip: "Enabled", detail: ""), date: Date())
    }

    func testReadsAgainOnlyWhileTheStateStillContradictsTheChange() async {
        let request = OperationRequest(.stopIndexing, volume: Self.snapshot(.enabled).volumes[0])
        let readings: [Snapshot] = [Self.snapshot(.enabled), Self.snapshot(.enabled), Self.snapshot(.disabled), Self.snapshot(.searchDisabled)]
        let reads = Counter()
        let observed = await SettlingRead.snapshot(delay: .zero, until: {
            request.outcome(for: CommandResult(status: 0, output: ""), snapshot: $0) != .unconfirmed
        }, read: { reads.value += 1; return readings[min(reads.value - 1, readings.count - 1)] })
        XCTAssertEqual(reads.value, 3)
        XCTAssertEqual(observed.volumes[0].indexing, .disabled)
    }

    func testGivesUpAfterTheLastAttemptAndKeepsTheFinalReading() async {
        let reads = Counter()
        let observed = await SettlingRead.snapshot(attempts: 3, delay: .zero, until: { _ in false },
                                                   read: { reads.value += 1; return Self.snapshot(.enabled) })
        XCTAssertEqual(reads.value, 3)
        let single = Counter()
        _ = await SettlingRead.snapshot(attempts: 1, delay: .zero, until: { _ in false },
                                        read: { single.value += 1; return Self.snapshot(.enabled) })
        XCTAssertEqual(single.value, 1)
    }

    func testAFailedChangeIsSettledAtOnce() async {
        let request = OperationRequest(.eraseIndex, volume: Self.snapshot(.enabled).volumes[0])
        let denied = CommandResult(status: 1, output: "Operation not permitted")
        let reads = Counter()
        _ = await SettlingRead.snapshot(delay: .zero, until: {
            request.outcome(for: denied, snapshot: $0) != .unconfirmed
        }, read: { reads.value += 1; return Self.snapshot(.enabled) })
        XCTAssertEqual(reads.value, 1)
    }
}
