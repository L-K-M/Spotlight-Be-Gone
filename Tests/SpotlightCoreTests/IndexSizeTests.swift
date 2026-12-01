import Darwin
import XCTest
@testable import SpotlightCore

final class IndexSizeTests: XCTestCase {
    private func disk(path: String, uuid: String?) -> Volume {
        Volume(path: path, name: "Test disk", uuid: uuid, indexing: .disabled, indexingDetail: "", store: .unknown)
    }

    func testAcceptsOnlyCompleteDiskUsageOutput() {
        let date = Date(timeIntervalSince1970: 1)
        func reading(_ output: String, status: Int32 = 0) -> IndexSizeReading {
            IndexSizeProbe.reading(from: CommandResult(status: status, output: output), date: date)
        }
        XCTAssertEqual(reading("17\t."), .measured(bytes: 8704, at: date))
        XCTAssertEqual(reading("0\t."), .empty)
        XCTAssertEqual(reading("0\t.").bytes, 0)
        XCTAssertEqual(reading("absent"), .absent)
        XCTAssertEqual(reading("absent").bytes, 0)
        XCTAssertNil(reading("du: ./protected: Permission denied\n17\t.", status: 1).bytes)
        XCTAssertEqual(reading("du: ./protected: Operation not permitted", status: 1), .privacyRestricted)
        XCTAssertEqual(reading("du: ./protected: Permission denied\n17\t."), .needsAccess)
        for text in ["17\t./unexpected", "17\t.\nwarning", "9223372036854775807\t.", "-3\t.", "1.1\t."] {
            XCTAssertNil(reading(text).bytes)
        }
        XCTAssertNil(reading("The status check timed out.", status: -1).bytes)
        XCTAssertNil(reading("absent", status: 1).bytes)
    }

    func testVolumeGuardRejectsStaleOrUnverifiableLocations() async throws {
        let uuid = UUID().uuidString
        XCTAssertThrowsError(try IndexSizeProbe.guardedArguments(for: disk(path: "/Volumes/Test", uuid: nil)))
        XCTAssertThrowsError(try IndexSizeProbe.guardedArguments(for: disk(path: "/Volumes/line\nbreak", uuid: uuid)))
        let stale = disk(path: "/private/tmp", uuid: uuid)
        let result = await IndexSizeProbe.measure(stale)
        XCTAssertNil(result.bytes)
    }

    func testScanMatchesAllocatedBlocksAndSkipsLinkTargets() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }

        // Run the production read-only scan on an isolated directory tree.
        // Mount verification is exercised separately using an unmounted path.
        func measure(_ path: String = "/Volumes/Fixture") async -> IndexSizeReading {
            let script = """
            set -eu
            fail() { echo "$1" >&2; exit 1; }
            cd -P "$1"
            \(IndexSizeProbe.scanScript(for: path))
            printf '%s\\n' "$measurement"
            """
            let result = await CommandRunner.read("/bin/sh", ["-c", script, "fixture", root.path])
            return IndexSizeProbe.reading(from: result)
        }
        let absent = await measure()
        XCTAssertEqual(absent, .absent)

        let store = root.appendingPathComponent(".Spotlight-V100")
        try fm.createDirectory(at: store, withIntermediateDirectories: false)
        let sample = store.appendingPathComponent("index")
        try Data(repeating: 194, count: 32_768).write(to: sample)
        try fm.linkItem(at: sample, to: store.appendingPathComponent("linked-index"))
        let outside = root.appendingPathComponent("outside")
        try Data(repeating: 65, count: 98_304).write(to: outside)
        let link = store.appendingPathComponent("pointer")
        try fm.createSymbolicLink(at: link, withDestinationURL: outside)

        let expectedBytes = try [store, sample, link].reduce(Int64(0)) { sum, url in
            var info = stat()
            guard lstat(url.path, &info) == 0 else { throw POSIXError(.EIO) }
            return sum + Int64(info.st_blocks) * 512
        }
        XCTAssertGreaterThan(expectedBytes, 0)
        let measured = await measure()
        XCTAssertEqual(measured.bytes, expectedBytes)

        try fm.removeItem(at: store)
        let alternate = root.appendingPathComponent("private/var/db/Spotlight-V100/BootVolume")
        try fm.createDirectory(at: alternate, withIntermediateDirectories: true)
        try Data(repeating: 1, count: 65_536).write(to: alternate.appendingPathComponent("index"))
        let external = await measure()
        XCTAssertEqual(external, .absent)
        let startup = await measure("/")
        XCTAssertGreaterThan(try XCTUnwrap(startup.bytes), 0)
        XCTAssertEqual(spotlightIndexPaths(for: "/Volumes/Fixture"), ["/Volumes/Fixture/.Spotlight-V100"])
        XCTAssertEqual(spotlightIndexPaths(for: "/").count, 2)

        let intermediate = root.appendingPathComponent("private")
        let moved = root.appendingPathComponent("original")
        try fm.moveItem(at: intermediate, to: moved)
        try fm.createSymbolicLink(at: intermediate, withDestinationURL: moved)
        let unsafeAlternate = await measure("/")
        XCTAssertNil(unsafeAlternate.bytes)
        try fm.createSymbolicLink(at: store, withDestinationURL: root)
        let symlink = await measure()
        XCTAssertNil(symlink.bytes)
    }
}
