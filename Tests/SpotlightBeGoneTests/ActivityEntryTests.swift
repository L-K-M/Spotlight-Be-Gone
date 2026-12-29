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
}
