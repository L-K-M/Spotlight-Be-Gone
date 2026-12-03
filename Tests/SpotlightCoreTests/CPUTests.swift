import XCTest
@testable import SpotlightCore

final class CPUTests: XCTestCase {
    private let support = "/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/Metadata.framework/Versions/A/Support"

    // Columns match CPUSample.psArguments: pid, etime, time, %cpu, command path.
    private func reading(_ rows: [String], status: Int32 = 0) -> CommandResult {
        CommandResult(status: status, output: rows.joined(separator: "\n"))
    }

    func testFirstReadingSumsDecayedEstimatesAndCanExceedOneCore() throws {
        let date = Date(timeIntervalSince1970: 123)
        let result = reading([
            "  134 04-06:39:57 329:09.31   9.9 \(support)/mds",
            "40625       01:35   0:01.75  80.1 \(support)/mdworker_shared",
            "40629       01:35   0:01.66  40.2 \(support)/mdworker",
            "40630       01:35   0:00.00   0.0 \(support)/mdworker32",
            "  700    02:10:00   0:12.00   2.1 /usr/libexec/spotlightknowledged.updater",
            "  285 04-06:39:56  27:30.02   0.1 \(support)/mds_stores",
            "  310 04-06:39:56   1:00.00   3.0 \(support)/corespotlightd",
            "  311       10:00   0:00.10   0.0 /usr/libexec/spotlightknowledged.importer",
            "  900       10:00   0:01.00   5.0 /tmp/mds",
            "  901       10:00   0:01.00  99.0 /Applications/App Tamer.app/Contents/Resources/SpotlightAggregator.app/Contents/MacOS/SpotlightAggregator",
            "  902       10:00   0:01.00  20.0 /usr/libexec/spotlightknowledged.other"
        ])
        let sample = try CPUSample.sample(from: result, at: date, uptime: 1000, after: nil).sample
        XCTAssertEqual(sample.date, date)
        XCTAssertEqual(sample.families.map(\.name), ["Spotlight Indexer", "mds", "corespotlightd", "spotlightknowledged.updater", "mds_stores", "spotlightknowledged.importer"])
        XCTAssertEqual(sample.indexerCount, 3)
        XCTAssertEqual(sample.indexerCPU, 120.3, accuracy: 0.001)
        XCTAssertEqual(sample.total, 135.4, accuracy: 0.001)
    }

    func testLaterReadingsMeasureCPUTimeUsedSinceThePreviousOne() throws {
        let first = reading([
            "  134 04-06:39:57 329:09.31  40.0 \(support)/mds",
            "40625       01:35   0:01.75  90.0 \(support)/mdworker_shared",
            "40626       01:35   0:02.00  50.0 \(support)/mdworker_shared"
        ])
        let start = try CPUSample.sample(from: first, at: Date(), uptime: 1000, after: nil)
        // Three seconds later: mds used 0.30 s, one worker 1.50 s, the other is idle
        // but ps still shows a decaying estimate, and a new worker used 0.60 s.
        let second = reading([
            "  134 04-06:40:00 329:09.61  39.0 \(support)/mds",
            "40625       01:38   0:03.25  85.0 \(support)/mdworker_shared",
            "40626       01:38   0:02.00  45.0 \(support)/mdworker_shared",
            "41000       00:02   0:00.60  20.0 \(support)/mdworker_shared"
        ])
        let sample = try CPUSample.sample(from: second, at: Date(), uptime: 1003, after: start.baseline).sample
        XCTAssertEqual(sample.families.first { $0.name == "mds" }?.percent ?? -1, 10, accuracy: 0.001)
        XCTAssertEqual(sample.indexerCount, 3)
        XCTAssertEqual(sample.indexerCPU, (1.5 + 0 + 0.6) / 3 * 100, accuracy: 0.001)
    }

    func testReusedOrUnseenProcessesNeverUseAStaleBaseline() throws {
        let first = reading(["  500       10:00   5:00.00  30.0 \(support)/mds_stores"])
        let start = try CPUSample.sample(from: first, at: Date(), uptime: 50, after: nil)
        let second = reading([
            // PID 500 now belongs to a new, younger worker: count its own CPU time.
            "  500       00:01   0:00.30  10.0 \(support)/mdworker_shared",
            // Older than the interval but missing from the baseline: fall back to %cpu.
            "  600       05:00   1:00.00   7.5 \(support)/mds_stores"
        ])
        let sample = try CPUSample.sample(from: second, at: Date(), uptime: 53, after: start.baseline).sample
        XCTAssertEqual(sample.indexerCPU, 10, accuracy: 0.001)
        XCTAssertEqual(sample.families.first { $0.name == "mds_stores" }?.percent ?? -1, 7.5, accuracy: 0.001)

        // A clock that did not advance cannot divide by zero; it reuses the estimate.
        let same = try CPUSample.sample(from: second, at: Date(), uptime: 50, after: start.baseline).sample
        XCTAssertEqual(same.indexerCPU, 10, accuracy: 0.001)
    }

    func testAStaleBaselineFallsBackToTheEstimateInsteadOfAveragingTheGap() throws {
        let first = reading(["40625 01:35 0:01.00 90.0 \(support)/mdworker_shared"])
        let start = try CPUSample.sample(from: first, at: Date(), uptime: 1000, after: nil)
        // The window was hidden for half a minute; the worker used 15 s of CPU early on.
        let later = reading(["40625 02:05 0:16.00 4.0 \(support)/mdworker_shared"])
        let sample = try CPUSample.sample(from: later, at: Date(), uptime: 1030, after: start.baseline)
        XCTAssertEqual(sample.sample.indexerCPU, 4, accuracy: 0.001)
        // The new reading becomes the baseline, so the next interval is measured again.
        let next = reading(["40625 02:08 0:16.30 4.0 \(support)/mdworker_shared"])
        let resumed = try CPUSample.sample(from: next, at: Date(), uptime: 1033, after: sample.baseline).sample
        XCTAssertEqual(resumed.indexerCPU, 10, accuracy: 0.001)
    }

    func testPsTimeFormats() {
        XCTAssertEqual(CPUSample.cpuSeconds("0:01.75"), 1.75)
        let longRun: Double = 424 * 60 + 40.51
        XCTAssertEqual(CPUSample.cpuSeconds("424:40.51") ?? 0, longRun, accuracy: 0.0001)
        XCTAssertEqual(CPUSample.cpuSeconds("1:02:03.50"), 3723.5)
        XCTAssertEqual(CPUSample.elapsedSeconds("01:35"), 95)
        XCTAssertEqual(CPUSample.elapsedSeconds("02:10:00"), 7800)
        let fourDays: Double = 4 * 86_400 + 6 * 3600 + 39 * 60 + 57
        XCTAssertEqual(CPUSample.elapsedSeconds("04-06:39:57"), fourDays)
        for invalid in ["", "12", "1:75", "a:01", "1:-1", "1::2", "1:02.5.1", "-1:00", "1:2:3:4"] {
            XCTAssertNil(CPUSample.cpuSeconds(Substring(invalid)), invalid)
        }
        XCTAssertNil(CPUSample.elapsedSeconds("01:02.50"))
        XCTAssertNil(CPUSample.elapsedSeconds("x-01:00"))
    }

    func testProcessAbsenceAndSampleFailureAreDifferent() throws {
        let noMatches = try CPUSample.sample(from: reading(["  1 01:00 0:00.70 0.7 /usr/bin/true"]),
                                             at: Date(), uptime: 1, after: nil).sample
        XCTAssertEqual(noMatches.total, 0)
        XCTAssertTrue(noMatches.families.isEmpty)
        XCTAssertThrowsError(try CPUSample.rows(from: reading(["  134 01:00 0:00.10 0.0 \(support)/mds"], status: 5)))
        for input in ["", "unparseable", "134 01:00 0:00.10 nan \(support)/mds", "134 01:00 0:00.10 -2.0 \(support)/mds"] {
            XCTAssertThrowsError(try CPUSample.rows(from: reading([input])), input)
        }
    }

    func testAWarningLineDoesNotDiscardTheOtherProcesses() throws {
        let result = reading([
            "ps: warning: something unexpected",
            "  134 04-06:39:57 329:09.31   9.9 \(support)/mds"
        ])
        let sample = try CPUSample.sample(from: result, at: Date(), uptime: 1, after: nil).sample
        XCTAssertEqual(sample.families.map(\.name), ["mds"])
    }

    func testSamplerReadsTheRunningSystem() async throws {
        let sampler = CPUSampler()
        _ = try await sampler.next()
        let second = try await sampler.next()
        XCTAssertTrue(second.families.allSatisfy { $0.percent.isFinite && $0.percent >= 0 })
    }
}
