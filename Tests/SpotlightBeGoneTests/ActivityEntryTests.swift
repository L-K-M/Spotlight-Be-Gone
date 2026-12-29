import Foundation
import SpotlightCore
import XCTest
@testable import SpotlightBeGone

final class ActivityEntryTests: XCTestCase {
    private let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
        super.tearDown()
    }

    func testARestoredEntryKeepsTheDateOfItsChange() throws {
        let url = folder.appendingPathComponent("Action Log.json")
        let entry = ActivityEntry(request: OperationRequest(.unloadService), outcome: .failed,
                                  result: CommandResult(status: 1, output: "Operation not permitted"))
        try ActivityLogStore.save([entry], to: url)

        // Back-date the saved entry, as if the change ran on an earlier day.
        var saved = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: Any]])
        saved[0]["date"] = 1_700_000_000
        try JSONSerialization.data(withJSONObject: saved).write(to: url)

        let restored = ActivityLogStore.load(ActivityEntry.self, from: url)
        XCTAssertEqual(restored.count, 1)
        XCTAssertEqual(restored.first?.date, Date(timeIntervalSince1970: 1_700_000_000),
                       "A restored entry must show when its change ran, not when the log was loaded.")
        XCTAssertEqual(restored.first?.outcome, .failed)
    }

    func testCopiedLogHoldsEachCommandAndResultOnce() {
        let disk = Volume(path: "/Volumes/Archive", name: "Archive", uuid: "F58D5A71-D4E7-483E-B850-373F8F752411",
                          indexing: .enabled, indexingDetail: "", store: .present)
        let stopped = ActivityEntry(request: OperationRequest(.stopIndexing, volume: disk), outcome: .verified,
                                    result: CommandResult(status: 0, output: "Indexing disabled."))
        let failed = ActivityEntry(request: OperationRequest(.loadService), outcome: .failed,
                                   result: CommandResult(status: 5, output: "Bootstrap failed"))

        let blocks = ActivityEntry.text(for: [stopped, failed]).components(separatedBy: "\n\n")
        XCTAssertEqual(blocks.count, 2)
        XCTAssertTrue(blocks[0].contains("Turn off indexing · Archive · \(OperationOutcome.verified.rawValue)"), blocks[0])
        XCTAssertTrue(blocks[0].contains("  Command: \(stopped.request.preview)\n  Exit status: 0\n"), blocks[0])
        XCTAssertTrue(blocks[0].contains("  Output: Indexing disabled."), blocks[0])
        XCTAssertTrue(blocks[1].contains("  Exit status: 5\n"), blocks[1])
        XCTAssertEqual(blocks[1].components(separatedBy: "Bootstrap failed").count, 2, "The output is not repeated.")
    }
}
