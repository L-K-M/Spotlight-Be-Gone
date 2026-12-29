import XCTest
@testable import SpotlightCore

final class SamplingScheduleTests: XCTestCase {
    private let launch = ContinuousClock.now

    /// The seconds after launch at which measurements start, when each check happens on time.
    private func starts(until end: Double, visible: (Double) -> Bool, inBackground: Bool = true) -> [Double] {
        var schedule = SamplingSchedule()
        var starts: [Double] = []
        var now = launch
        while true {
            let seconds = launch.duration(to: now) / .seconds(1)
            guard seconds <= end else { return starts }
            if schedule.start(at: now, visible: visible(seconds), inBackground: inBackground) { starts.append(seconds) }
            let next = schedule.nextCheck(after: now)
            XCTAssertGreaterThan(next, now, "A check in the past would spin.")
            now = max(next, now.advanced(by: .seconds(0.5)))
        }
    }

    func testTheVisibleWindowIsMeasuredEveryThreeSeconds() {
        XCTAssertEqual(starts(until: 12) { _ in true }, [0, 3, 6, 9, 12])
    }

    func testTheBackgroundIsMeasuredEveryTenSeconds() {
        XCTAssertEqual(starts(until: 40) { _ in false }, [0, 10, 20, 30, 40])
    }

    func testClosingAndOpeningTheWindowSwitchesTheInterval() {
        XCTAssertEqual(starts(until: 32) { $0 < 5 || $0 > 24 }, [0, 3, 13, 23, 26, 29, 32])
    }

    func testAHiddenWindowWithoutTheMenuBarItemIsNotMeasured() {
        XCTAssertEqual(starts(until: 60, visible: { $0 < 4 }, inBackground: false), [0, 3])
    }
}
