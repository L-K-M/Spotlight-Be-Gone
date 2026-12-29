import XCTest
@testable import SpotlightCore

final class CPUHistoryTests: XCTestCase {
    private let start = CPUHistory.Moment(date: Date(timeIntervalSince1970: 1_000), instant: .now)

    /// A moment `seconds` after the start; `clockShift` is how far the wall clock was corrected.
    private func moment(_ seconds: Double, clockShift: Double = 0) -> CPUHistory.Moment {
        CPUHistory.Moment(date: start.date.addingTimeInterval(seconds + clockShift),
                          instant: start.instant.advanced(by: .seconds(seconds)))
    }

    private func worker(_ seconds: Double) -> [ProcessCPUTime] {
        let support = "/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/Metadata.framework/Versions/A/Support"
        return [ProcessCPUTime(pid: 1, executable: "\(support)/mdworker_shared", seconds: seconds)]
    }

    func testTheFirstTableOnlySetsTheBaseline() {
        var history = CPUHistory(window: 60)
        history.record(worker(10), at: moment(0), cadence: 3)
        XCTAssertTrue(history.samples.isEmpty)
        history.record(worker(11.5), at: moment(3), cadence: 3)
        XCTAssertEqual(history.samples.map(\.indexerCPU), [50])
    }

    func testAClockCorrectionDoesNotDistortTheReading() {
        for shift in [-3_600.0, 3_600] {
            var history = CPUHistory(window: 60)
            history.record(worker(0), at: moment(0), cadence: 3)
            history.record(worker(0.3), at: moment(3), cadence: 3)
            history.record(worker(1.8), at: moment(6, clockShift: shift), cadence: 3)
            XCTAssertEqual(history.samples.count, 1, "Samples dated by the old clock are dropped.")
            XCTAssertEqual(history.samples[0].indexerCPU, 50, accuracy: 0.001)
            history.record(worker(1.8), at: moment(9, clockShift: shift), cadence: 3)
            XCTAssertEqual(history.samples.count, 2)
        }
    }

    func testAGapStartsANewHistoryInsteadOfAveragingOverIt() {
        var history = CPUHistory(window: 60)
        history.record(worker(0), at: moment(0), cadence: 3)
        history.record(worker(0.3), at: moment(3), cadence: 3)
        history.record(worker(20), at: moment(30), cadence: 3)
        XCTAssertTrue(history.samples.isEmpty)
        history.record(worker(20.6), at: moment(33), cadence: 3)
        XCTAssertEqual(history.samples.count, 1)
        XCTAssertEqual(history.samples[0].indexerCPU, 20, accuracy: 0.001)
    }

    func testABackgroundTableIsKeptForTwoOfItsOwnIntervals() {
        var history = CPUHistory(window: 60)
        history.record(worker(0), at: moment(0), cadence: 10)
        history.record(worker(1.8), at: moment(18), cadence: 3)
        XCTAssertEqual(history.samples.count, 1)
    }

    func testSamplesOlderThanTheWindowAreDropped() {
        var history = CPUHistory(window: 60)
        for tick in 0...30 { history.record(worker(0), at: moment(Double(tick) * 3), cadence: 3) }
        XCTAssertEqual(history.samples.first?.date, moment(30).date)
        XCTAssertEqual(history.samples.last?.date, moment(90).date)
    }

    func testClosingTheWindowKeepsTheHistory() {
        var history = CPUHistory(window: 600)
        history.record(worker(0), at: moment(0), cadence: 3)
        history.record(worker(0.3), at: moment(3), cadence: 3)
        // The window closed: the next table is read at the background cadence.
        history.record(worker(1.5), at: moment(15), cadence: 10)
        XCTAssertEqual(history.samples.count, 2)
        XCTAssertEqual(history.samples[1].indexerCPU, 10, accuracy: 0.001)
    }

    func testThePageTakesOnlyTheLastMinute() {
        var history = CPUHistory(window: 600)
        for tick in 0...100 { history.record(worker(0), at: moment(Double(tick) * 3), cadence: 3) }
        XCTAssertEqual(history.samples.count, 100)
        let minute = CPUHistory.samples(history.samples, within: 60)
        XCTAssertEqual(minute.first?.date, moment(240).date)
        XCTAssertEqual(minute.last?.date, moment(300).date)
        XCTAssertTrue(CPUHistory.samples([], within: 60).isEmpty)
    }
}
