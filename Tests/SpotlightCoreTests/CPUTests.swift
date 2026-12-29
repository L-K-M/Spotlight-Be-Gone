import XCTest
@testable import SpotlightCore

final class CPUTests: XCTestCase {
    private let support = "/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/Metadata.framework/Versions/A/Support"
    private let date = Date(timeIntervalSince1970: 123)

    private func process(_ pid: Int32, _ name: String, _ seconds: Double) -> ProcessCPUTime {
        ProcessCPUTime(pid: pid, executable: "\(support)/\(name)", seconds: seconds)
    }

    func testDeltaSumsProcessFamiliesOverTheIntervalAndCanExceedOneCore() {
        let earlier = [process(1, "mds", 10), process(2, "mdworker_shared", 20), process(3, "mdworker_shared", 20),
                       process(4, "mdworker", 20), process(5, "mds_stores", 10), process(6, "corespotlightd", 10),
                       process(7, "mdworker32", 20), process(8, "mdbulkimport", 10)]
        let later = [process(1, "mds", 10.08), process(2, "mdworker_shared", 21.6), process(3, "mdworker_shared", 20.6),
                     process(4, "mdworker", 20), process(5, "mds_stores", 10.16), process(6, "corespotlightd", 10),
                     process(7, "mdworker32", 20.12), process(8, "mdbulkimport", 10)]
        let sample = CPUSample.delta(from: earlier, to: later, over: 2, at: date)
        XCTAssertEqual(sample.date, date)
        // Families keep a fixed order, Spotlight Indexer first and the rest by name.
        XCTAssertEqual(sample.families.map(\.name), ["Spotlight Indexer", "corespotlightd", "mdbulkimport", "mds", "mds_stores"])
        XCTAssertEqual(sample.indexerCount, 4)
        XCTAssertEqual(sample.indexerCPU, 116, accuracy: 0.001)
        XCTAssertEqual(sample.families[3].percent, 4, accuracy: 0.001)
        XCTAssertEqual(sample.families[4].percent, 8, accuracy: 0.001)
        XCTAssertEqual(sample.total, 128, accuracy: 0.001)
    }

    func testAFamilyListsItsProcessesBusiestFirst() {
        let earlier = [process(1, "mdworker_shared", 5), process(2, "mdworker", 5), process(3, "mdworker_shared", 5),
                       process(4, "mds", 5)]
        let later = [process(1, "mdworker_shared", 5), process(2, "mdworker", 6), process(3, "mdworker_shared", 5),
                     process(4, "mds", 5.2)]
        let sample = CPUSample.delta(from: earlier, to: later, over: 2, at: date)
        let indexer = sample.families[0]
        XCTAssertEqual(indexer.processes.map(\.pid), [2, 1, 3], "Equal readings keep their order by PID.")
        XCTAssertEqual(indexer.processes.map(\.percent), [50, 0, 0])
        XCTAssertEqual(indexer.processes[0].name, "mdworker")
        XCTAssertEqual(indexer.count, 3)
        XCTAssertEqual(indexer.percent, 50, accuracy: 0.001)
        XCTAssertEqual(sample.families[1].processes.map(\.pid), [4])
    }

    func testPestLevelFollowsTheIndexerShare() {
        XCTAssertEqual(PestLevel(indexerCPU: 0), .clear)
        XCTAssertEqual(PestLevel(indexerCPU: 0.9), .clear)
        XCTAssertEqual(PestLevel(indexerCPU: 1), .active)
        XCTAssertEqual(PestLevel(indexerCPU: 24.9), .active)
        XCTAssertEqual(PestLevel(indexerCPU: 25), .infestation)
    }

    func testThePestIsGoneOnlyWhenNoVolumeIsIndexedAndTheIndexerIsQuiet() {
        func level(_ cpu: Double, _ states: [IndexingState]) -> PestLevel {
            PestLevel(indexerCPU: cpu, volumes: states.map {
                Volume(path: "/Volumes/Test", name: "Test", uuid: nil, indexing: $0, indexingDetail: "", store: .unknown)
            })
        }
        XCTAssertEqual(level(0, [.disabled, .searchDisabled]), .gone)
        XCTAssertEqual(level(0, [.serverOff]), .gone)
        XCTAssertEqual(level(0, [.disabled, .enabled]), .clear)
        XCTAssertEqual(level(0, [.disabled, .unknown]), .clear)
        XCTAssertEqual(level(0, []), .clear)
        XCTAssertEqual(level(40, [.disabled]), .infestation, "A busy indexer is not gone, whatever the setting says.")
    }

    func testProcessesThatStartedInsideTheIntervalBringTheirWholeCounter() {
        // PID 7 changed executable and PID 2 restarted with a smaller counter: both are
        // new processes, and PID 9 is simply new. Each spent all of its time in the interval.
        let earlier = [process(1, "mds_stores", 29.5), process(2, "mdworker_shared", 40), process(7, "mdworker_shared", 100)]
        let later = [process(1, "mds_stores", 30), process(2, "mdworker_shared", 0.3), process(7, "mds", 5), process(9, "mds", 1)]
        let sample = CPUSample.delta(from: earlier, to: later, over: 2, at: date)
        XCTAssertEqual(sample.families.map(\.name), ["Spotlight Indexer", "mds", "mds_stores"])
        XCTAssertEqual(sample.families[1].percent, 300, accuracy: 0.001)
        XCTAssertEqual(sample.families[2].percent, 25, accuracy: 0.001)
        XCTAssertEqual(sample.indexerCPU, 15, accuracy: 0.001)
        XCTAssertEqual(sample.indexerCount, 1)
    }

    func testIdleAndUntrackedProcessesDoNotInflateTheSample() {
        let earlier = [process(1, "mds", 10), process(2, "mdworker_shared", 20), process(3, "login", 1)]
        let later = [process(1, "mds", 10), process(2, "mdworker_shared", 20), process(3, "login", 9)]
        let sample = CPUSample.delta(from: earlier, to: later, over: 3, at: date)
        XCTAssertEqual(sample.families.map(\.name), ["Spotlight Indexer", "mds"])
        XCTAssertEqual(sample.total, 0)
        XCTAssertEqual(sample.indexerCount, 1)
        XCTAssertTrue(CPUSample.delta(from: earlier, to: later, over: 0, at: date).families.isEmpty)
        XCTAssertTrue(CPUSample.delta(from: [], to: [], over: 3, at: date).families.isEmpty)
    }

    func testProcessTableParsesAccumulatedTimeAndRejectsPartialReadings() throws {
        let output = """
              134 329:39.50 \(support)/mds
              285  0:00.03 \(support)/mds_stores
              410 597:56.23 \(support)/mdworker_shared
              411    0:00.00 /usr/libexec/spotlightknowledged.updater
              412  1:02.50 /Applications/App Tamer.app/Contents/Resources/SpotlightAggregator
            """
        let processes = try ProcessCPUReader.parse(.init(status: 0, output: output))
        XCTAssertEqual(processes.count, 5)
        XCTAssertEqual(processes[0], ProcessCPUTime(pid: 134, executable: "\(support)/mds", seconds: 329 * 60 + 39.5))
        XCTAssertEqual(processes[1].pid, 285)
        XCTAssertEqual(processes[1].seconds, 0.03, accuracy: 0.0001)
        XCTAssertEqual(processes[2].seconds, 597 * 60 + 56.23, accuracy: 0.0001)
        XCTAssertEqual(processes[3].executable, "/usr/libexec/spotlightknowledged.updater")
        XCTAssertEqual(processes[4].executable, "/Applications/App Tamer.app/Contents/Resources/SpotlightAggregator")

        XCTAssertEqual(try XCTUnwrap(ProcessCPUReader.cpuSeconds("0:11.68")), 11.68, accuracy: 0.0001)
        for field in ["11.68", "1:2:3.00", "1:60", "-1:00.00", "nan", ":", ""] {
            XCTAssertNil(ProcessCPUReader.cpuSeconds(Substring(field)), field)
        }
        XCTAssertThrowsError(try ProcessCPUReader.parse(.init(status: 0, output: "")))
        XCTAssertThrowsError(try ProcessCPUReader.parse(.init(status: 5, output: "410 597:56.23 \(support)/mdworker_shared")))
    }

    func testRowsWithoutACommandKeepTheirTimeAndJunkRowsAreSkipped() throws {
        // Zombies and processes between execs print no command; a row without a
        // usable PID and time cannot be a tracked process and is skipped.
        let output = """
              410 597:56.23 \(support)/mdworker_shared
              411    0:00.03
            no command
            """
        let processes = try ProcessCPUReader.parse(.init(status: 0, output: output))
        XCTAssertEqual(processes.count, 2)
        XCTAssertEqual(processes[1], ProcessCPUTime(pid: 411, executable: "", seconds: 0.03))

        let earlier = [process(1, "mds", 10), ProcessCPUTime(pid: 411, executable: "", seconds: 0.03)]
        let later = [process(1, "mds", 10.1), ProcessCPUTime(pid: 411, executable: "\(support)/mdworker_shared", seconds: 0.53)]
        let sample = CPUSample.delta(from: earlier, to: later, over: 2, at: date)
        XCTAssertEqual(sample.indexerCPU, 25, accuracy: 0.001)
        XCTAssertEqual(sample.families.last?.percent ?? 0, 5, accuracy: 0.001)
        // A PID whose counter went backwards is a new process whatever it printed before.
        let reused = [process(1, "mds", 10), ProcessCPUTime(pid: 411, executable: "", seconds: 9)]
        let restarted = CPUSample.delta(from: reused, to: later, over: 2, at: date)
        XCTAssertEqual(restarted.indexerCPU, 26.5, accuracy: 0.001)
    }
}
