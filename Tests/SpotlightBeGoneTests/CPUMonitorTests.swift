import AppKit
import XCTest
@testable import SpotlightBeGone
@testable import SpotlightCore

@MainActor
final class CPUMonitorTests: XCTestCase {
    private actor Attempts {
        private(set) var count = 0
        func fail() throws -> [ProcessCPUTime] {
            count += 1
            throw CocoaError(.executableLoad)
        }
    }

    func testAFailedBackgroundMeasurementWaitsForItsNextTurn() async throws {
        _ = NSApplication.shared // The monitor asks it for visible windows; a test has none.
        let attempts = Attempts()
        let monitor = CPUMonitor(schedule: SamplingSchedule(visibleInterval: 0.02, backgroundInterval: 0.4),
                                 read: { try await attempts.fail() })
        let clock = ContinuousClock()
        let start = clock.now
        let run = Task { await monitor.run(samplingInBackground: { true }) }
        try await clock.sleep(for: .seconds(1))
        run.cancel()
        await run.value

        // Bounded by the time that really passed, so that a busy Mac cannot fail the test.
        let turns = Int((start.duration(to: clock.now) / .seconds(0.4)).rounded(.down)) + 1
        let count = await attempts.count
        XCTAssertGreaterThan(count, 0)
        XCTAssertLessThanOrEqual(count, turns)
        XCTAssertNotNil(monitor.error)
    }
}
