import XCTest
@testable import SpotlightCore

final class PestMoodTests: XCTestCase {
    private func disk(_ state: IndexingState) -> Volume {
        Volume(path: "/Volumes/Test", name: "Test", uuid: nil, indexing: state, indexingDetail: "", store: .unknown)
    }

    func testTheBugIsGoneOnlyWhenEveryVisibleVolumeIsOff() {
        XCTAssertEqual(PestMood.from(recentIndexerCPU: [80], volumes: [disk(.disabled), disk(.searchDisabled)]), .gone)
        XCTAssertNotEqual(PestMood.from(recentIndexerCPU: [], volumes: [disk(.disabled), disk(.enabled)]), .gone)
        XCTAssertNotEqual(PestMood.from(recentIndexerCPU: [], volumes: [disk(.disabled), disk(.unknown)]), .gone)
        XCTAssertEqual(PestMood.from(recentIndexerCPU: [], volumes: []), .resting)
        XCTAssertEqual(PestMood.from(recentIndexerCPU: [], volumes: nil), .resting)
    }

    func testTheMoodFollowsTheAverageOfRecentSamples() {
        let on = [disk(.enabled)]
        XCTAssertEqual(PestMood.from(recentIndexerCPU: [4.9], volumes: on), .resting)
        XCTAssertEqual(PestMood.from(recentIndexerCPU: [5], volumes: on), .scurrying(intensity: 0.05))
        // One idle sample after two busy ones keeps the bug running: the mood is smoothed.
        XCTAssertEqual(PestMood.from(recentIndexerCPU: [10, 10, 0], volumes: on), .scurrying(intensity: 20.0 / 3 / 100))
        XCTAssertEqual(PestMood.from(recentIndexerCPU: [240, 180], volumes: on), .scurrying(intensity: 1))
        XCTAssertEqual(PestMood.from(recentIndexerCPU: [.nan, -1], volumes: on), .resting)
    }
}
