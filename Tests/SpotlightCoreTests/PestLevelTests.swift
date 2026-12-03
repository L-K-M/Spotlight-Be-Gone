import XCTest
@testable import SpotlightCore

final class PestLevelTests: XCTestCase {
    func testClassifyUsesOneCoreAsTheSwarmThreshold() {
        XCTAssertEqual(PestLevel.classify(indexerCPU: 0), .quiet)
        XCTAssertEqual(PestLevel.classify(indexerCPU: 24.9), .quiet)
        XCTAssertEqual(PestLevel.classify(indexerCPU: 25), .nuisance)
        XCTAssertEqual(PestLevel.classify(indexerCPU: 99.9), .nuisance)
        XCTAssertEqual(PestLevel.classify(indexerCPU: 100), .swarm)
        XCTAssertEqual(PestLevel.classify(indexerCPU: 412.5), .swarm)
    }

    func testClassifyTreatsNonFiniteAndNegativeReadingsAsQuiet() {
        XCTAssertEqual(PestLevel.classify(indexerCPU: .nan), .quiet)
        XCTAssertEqual(PestLevel.classify(indexerCPU: .infinity), .quiet)
        XCTAssertEqual(PestLevel.classify(indexerCPU: -5), .quiet)
    }

    func testSustainedTakesTheWorstRecentSample() {
        XCTAssertEqual(PestLevel.sustained(indexerCPU: [0, 0, 0]), .quiet)
        XCTAssertEqual(PestLevel.sustained(indexerCPU: [10, 300, 0]), .swarm)
        XCTAssertEqual(PestLevel.sustained(indexerCPU: [0, 40]), .nuisance)
        XCTAssertEqual(PestLevel.sustained(indexerCPU: []), .quiet)
    }

    func testSustainedIgnoresSamplesOutsideTheWindow() {
        let history = [500.0] + [Double](repeating: 0, count: 20)
        XCTAssertEqual(PestLevel.sustained(indexerCPU: history, window: 5), .quiet)
        XCTAssertEqual(PestLevel.sustained(indexerCPU: history, window: 21), .swarm)
    }

    func testSeverityOrdersQuietBelowNuisanceBelowSwarm() {
        XCTAssertLessThan(PestLevel.quiet.severity, PestLevel.nuisance.severity)
        XCTAssertLessThan(PestLevel.nuisance.severity, PestLevel.swarm.severity)
        XCTAssertEqual(PestLevel.allCases.map(\.severity), [0, 1, 2])
    }
}
