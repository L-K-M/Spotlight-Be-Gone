import XCTest
@testable import SpotlightCore

final class CPUTests: XCTestCase {
    private let support = "/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/Metadata.framework/Versions/A/Support"

    func testCpuIsSummedAcrossProcessesAndCanExceedOneCore() throws {
        let date = Date(timeIntervalSince1970: 123)
        let sample = try CPUSample.parse(.init(status: 0, output: """
                9.9 \(support)/mds
               80.1 \(support)/mdworker_shared
               40.2 \(support)/mdworker
                0.0 \(support)/mdworker32
                2.1 /usr/libexec/spotlightknowledged.updater
                0.1 \(support)/mds_stores
                3.0 \(support)/corespotlightd
                0.0 /usr/libexec/spotlightknowledged.importer
                5.0 /tmp/mds
               99.0 /Applications/App Tamer.app/Contents/Resources/SpotlightAggregator.app/Contents/MacOS/SpotlightAggregator
               20.0 /usr/libexec/spotlightknowledged.other
            """), at: date)
        XCTAssertEqual(sample.date, date)
        XCTAssertEqual(sample.families.map(\.name), ["Spotlight Indexer", "mds", "corespotlightd", "spotlightknowledged.updater", "mds_stores", "spotlightknowledged.importer"])
        XCTAssertEqual(sample.indexerCount, 3)
        XCTAssertEqual(sample.indexerCPU, 120.3, accuracy: 0.001)
        XCTAssertEqual(sample.total, 135.4, accuracy: 0.001)
    }

    func testParseKeepsIndividualProcessesWithPids() throws {
        let sample = try CPUSample.parse(.init(status: 0, output: """
                412 80.1 \(support)/mdworker_shared
                98 40.2 \(support)/mdworker
                77 0.0 \(support)/mdworker32
                55 9.9 \(support)/mds
                12 0.5 /usr/bin/true
            """))
        let indexer = sample.processes(inFamily: CPUSample.indexerName)
        XCTAssertEqual(indexer.map(\.pid), [412, 98, 77])
        XCTAssertEqual(indexer.first?.executableName, "mdworker_shared")
        XCTAssertEqual(indexer.first?.path, "\(support)/mdworker_shared")
        XCTAssertEqual(sample.processes(inFamily: "mds").map(\.pid), [55])
        XCTAssertTrue(sample.processes(inFamily: "corespotlightd").isEmpty)
        XCTAssertEqual(sample.processes.count, 4)
    }

    func testLegacyRowsWithoutPidStillParse() throws {
        let sample = try CPUSample.parse(.init(status: 0, output: "12.5 \(support)/mds"))
        XCTAssertEqual(sample.families.map(\.name), ["mds"])
        XCTAssertTrue(sample.processes.isEmpty)
        XCTAssertTrue(CPUSample.family(forPath: "\(support)/mdworker") == CPUSample.indexerName)
        XCTAssertEqual(CPUSample.family(forPath: "\(support)/mds"), "mds")
        XCTAssertNil(CPUSample.family(forPath: "/usr/bin/true"))
    }

    func testProcessAbsenceAndSampleFailureAreDifferent() throws {
        let noMatches = try CPUSample.parse(.init(status: 0, output: "0.7 /usr/bin/true"))
        XCTAssertEqual(noMatches.total, 0)
        XCTAssertTrue(noMatches.families.isEmpty)
        XCTAssertThrowsError(try CPUSample.parse(.init(status: 5, output: "0.0 \(support)/mds")))
        for input in ["", "unparseable", "nan \(support)/mds", "-2.0 \(support)/mds"] {
            XCTAssertThrowsError(try CPUSample.parse(.init(status: 0, output: input)))
        }
    }
}
