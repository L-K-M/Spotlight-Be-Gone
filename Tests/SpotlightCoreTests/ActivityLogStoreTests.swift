import Foundation
import XCTest
@testable import SpotlightCore

final class ActivityLogStoreTests: XCTestCase {
    private struct Entry: Codable {
        let date: Date
        let request: OperationRequest
        let outcome: OperationOutcome
    }

    private let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        .appendingPathComponent("Log/Action Log.json")

    func testEntriesRoundTripThroughTheFile() throws {
        let file = url
        let date = Date(timeIntervalSince1970: 1_700_000_000.5)
        let volume = Volume(path: "/Volumes/Backup", name: "Backup", uuid: UUID().uuidString,
                            indexing: .disabled, indexingDetail: "Indexing disabled.", store: .present)
        let entries = [
            Entry(date: date, request: OperationRequest(.eraseIndex, volume: volume, indexSize: .measured(bytes: 8192, at: date)),
                  outcome: .verified),
            Entry(date: date, request: OperationRequest(.unloadService), outcome: .failed),
            Entry(date: date, request: OperationRequest(.rebuildIndex, volume: volume, indexSize: .unavailable("Timed out")), outcome: .requested),
        ]
        try ActivityLogStore.save(entries, to: file)
        let loaded = ActivityLogStore.load(Entry.self, from: file)
        XCTAssertEqual(loaded.count, 3)
        XCTAssertEqual(loaded[0].request.indexSize, .measured(bytes: 8192, at: date))
        XCTAssertEqual(loaded[0].date, date)
        XCTAssertEqual(loaded[1].request.kind, .unloadService)
        XCTAssertEqual(loaded[2].request.indexSize, .unavailable("Timed out"))
        XCTAssertEqual(loaded.map(\.outcome), [.verified, .failed, .requested])
    }

    func testMissingDamagedAndNewerFilesStillOpen() throws {
        XCTAssertTrue(ActivityLogStore.load(Entry.self, from: url).isEmpty)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)
        XCTAssertTrue(ActivityLogStore.load(Entry.self, from: url).isEmpty)
        let date = Date()
        let good = Entry(date: date, request: OperationRequest(.loadService), outcome: .verified)
        let encoded = try JSONEncoder().encode([good])
        var text = String(decoding: encoded, as: UTF8.self)
        text.removeLast()
        text += ",{\"date\":0,\"request\":{\"kind\":\"teleport\"},\"outcome\":\"Verified\"},"
        text += "{\"date\":0,\"request\":{\"kind\":\"loadService\",\"indexSize\":{\"state\":\"holodeck\"}},\"outcome\":\"Verified\"}]"
        try Data(text.utf8).write(to: url)
        let loaded = ActivityLogStore.load(Entry.self, from: url)
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded[0].request.kind, .loadService)
    }

    func testOnlyTheNewestEntriesAreKept() throws {
        let file = url
        let entries = (0..<ActivityLogStore.limit + 40).map { index in
            Entry(date: Date(timeIntervalSince1970: Double(index)), request: OperationRequest(.loadService), outcome: .verified)
        }
        try ActivityLogStore.save(entries, to: file)
        let loaded = ActivityLogStore.load(Entry.self, from: file)
        XCTAssertEqual(loaded.count, ActivityLogStore.limit)
        XCTAssertEqual(loaded.first?.date, entries.first?.date)
        XCTAssertEqual(loaded.last?.date, entries[ActivityLogStore.limit - 1].date)
    }
}
