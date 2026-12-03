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
        XCTAssertEqual(sample.families.map(\.name), ["Spotlight Indexer", "corespotlightd", "mds", "mds_stores",
                                                   "spotlightknowledged.importer", "spotlightknowledged.updater"])
        XCTAssertEqual(sample.indexerCount, 3)
        XCTAssertEqual(sample.indexerCPU, 120.3, accuracy: 0.001)
        XCTAssertEqual(sample.total, 135.4, accuracy: 0.001)
    }

    func testPestLevelFollowsTheIndexerShare() throws {
        XCTAssertEqual(PestLevel(indexerCPU: 0), .clear)
        XCTAssertEqual(PestLevel(indexerCPU: 0.9), .clear)
        XCTAssertEqual(PestLevel(indexerCPU: 1), .active)
        XCTAssertEqual(PestLevel(indexerCPU: 24.9), .active)
        XCTAssertEqual(PestLevel(indexerCPU: 25), .infestation)
        XCTAssertEqual(try CPUSample.parse(.init(status: 0, output: "30.0 \(support)/mdworker")).pestLevel, .infestation)
        XCTAssertEqual(try CPUSample.parse(.init(status: 0, output: "0.0 /usr/bin/true")).pestLevel, .clear)
    }

    func testProcessAbsenceAndSampleFailureAreDifferent() throws {
        let noMatches = try CPUSample.parse(.init(status: 0, output: "0.7 /usr/bin/true"))
        XCTAssertEqual(noMatches.total, 0)
        XCTAssertTrue(noMatches.families.isEmpty)
        XCTAssertThrowsError(try CPUSample.parse(.init(status: 5, output: "0.0 \(support)/mds")))
        for input in ["", "unparseable \(support)/mds", "nan \(support)/mds", "-2.0 \(support)/mds",
                      "0.0 \(support)/mdworker_shared\n\(support)/mds"] {
            XCTAssertThrowsError(try CPUSample.parse(.init(status: 0, output: input)))
        }
    }

    func testRowsWithoutACommandDoNotBlankTheSample() throws {
        let sample = try CPUSample.parse(.init(status: 0, output: """
            0.0
            unparseable
            4.5 \(support)/mds
            1.5 /usr/bin/true
            """))
        XCTAssertEqual(sample.families.map(\.name), ["mds"])
        XCTAssertEqual(sample.total, 4.5, accuracy: 0.001)
        XCTAssertTrue(try CPUSample.parse(.init(status: 0, output: "0.0\nunparseable")).families.isEmpty)
    }
}
