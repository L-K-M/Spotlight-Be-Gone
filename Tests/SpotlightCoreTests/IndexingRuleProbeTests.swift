import Darwin
import Foundation
import XCTest
@testable import SpotlightCore

final class IndexingRuleProbeTests: XCTestCase {
    private static let uuid = "25A55AF4-D197-41C1-9BBF-7660CCEEDABF"
    private static let on = "Indexing enabled."
    private static let off = "Indexing disabled."
    private static let stopped = "Indexing and searching disabled."

    private struct Disk {
        let device: String
        let path: String
        var uuid = IndexingRuleProbeTests.uuid
    }

    /// Only executable and mount roots are redirected. Real sh, plist/XML parsing,
    /// directory pinning, status parsing, device checks and readback run unchanged.
    private final class Fixture {
        let root: URL
        let disk: Disk
        private let fileManager = FileManager.default

        init(startup: Bool = false) throws {
            let temporary = FileManager.default.temporaryDirectory.path
            guard let physicalPath = realpath(temporary, nil) else { throw POSIXError(.ENOENT) }
            defer { free(physicalPath) }
            root = URL(fileURLWithPath: String(cString: physicalPath), isDirectory: true).appendingPathComponent(UUID().uuidString)
            let relative = startup ? "Data" : "Volumes/Renamed drive ' (test)"
            disk = Disk(device: "disk80s1", path: root.appendingPathComponent(relative).path)
            try fileManager.createDirectory(atPath: disk.path, withIntermediateDirectories: true)
            try inventory([disk])
            try info(disk, name: "device.plist")
            try info(disk, name: "pinned.plist")
            try put("mount", disk.path)
            try executable("diskutil", #"""
            case "$1 $2" in
                "list -plist")
                    if [ -f "$base/listed" ] && [ -f "$base/next.plist" ]; then cat "$base/next.plist"; else cat "$base/list.plist"; fi
                    touch "$base/listed" ;;
                "info -plist")
                    if [ "$3" = . ]; then cat "$base/pinned.plist"
                    elif [ "$3" = disk80s1 ]; then cat "$base/device.plist"; else exit 1; fi ;;
                *) exit 1 ;;
            esac
            """#)
            try executable("mdutil", #"""
            selected=$(cat "$base/mount")
            case "$*" in
                "-s -V ."|"-s -V $selected")
                    [ "$#" = 3 ] && [ "$2" = -V ] || exit 1
                    if [ "$3" = . ]; then [ "$PWD" = "$selected" ] || exit 1
                    else [ "$3" = "$selected" ] && [ "$PWD" != "$selected" ] || exit 1; fi
                    n=$(wc -l < "$base/queries"); n=$((n + 1))
                    echo queried >> "$base/queries"
                    if [ -f "$base/header" ]; then header=$(cat "$base/header"); else header=$selected; fi
                    printf '%s:\n\t%b\n' "$header" "$(sed -n "${n}p" "$base/states")" ;;
                "-i off -V .")
                    [ "$#" = 4 ] && [ "$PWD" = "$selected" ] || exit 1
                    echo disabled >> "$base/actions"; [ ! -f "$base/deny" ] || exit 1 ;;
                *) exit 1 ;;
            esac
            """#)
            try executable("sleep", "exit 0")
        }

        deinit { try? fileManager.removeItem(at: root) }

        func put(_ file: String, _ value: String) throws {
            try Data(value.utf8).write(to: root.appendingPathComponent(file))
        }

        func inventory(_ disks: [Disk], name: String = "list.plist") throws {
            let entries = disks.map { ["DeviceIdentifier": $0.device, "VolumeUUID": $0.uuid, "MountPoint": $0.path] }
            try plist(["AllDisksAndPartitions": [["APFSVolumes": entries]]], name)
        }

        func info(_ disk: Disk, name: String, writable: Bool = true) throws {
            try plist(["DeviceIdentifier": disk.device, "DeviceNode": "/dev/" + disk.device,
                       "VolumeUUID": disk.uuid, "MountPoint": disk.path, "WritableVolume": writable], name)
        }

        private func plist(_ value: [String: Any], _ file: String) throws {
            let xml = try PropertyListSerialization.data(fromPropertyList: value, format: .xml, options: 0)
            try xml.write(to: root.appendingPathComponent(file))
        }

        private func executable(_ name: String, _ script: String) throws {
            try put(name, "#!/bin/sh\nset -eu\nbase=\(root.path)\n" + script)
            try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.appendingPathComponent(name).path)
        }

        func run(_ states: [String] = [], uuid: String = IndexingRuleProbeTests.uuid) async throws -> (status: Int32, actions: Int, queries: Int) {
            try put("queries", "")
            try put("actions", "")
            try put("states", states.map { $0.replacingOccurrences(of: "\n", with: "\\n") }.joined(separator: "\n"))
            try? fileManager.removeItem(at: root.appendingPathComponent("listed"))
            var script = IndexingRuleProbe.script
                .replacingOccurrences(of: "/System/Volumes/Data", with: root.path + "/Data")
                .replacingOccurrences(of: "/Volumes/", with: root.path + "/Volumes/")
            for tool in ["/usr/sbin/diskutil", "/usr/bin/mdutil", "/bin/sleep"] {
                let replacement = root.appendingPathComponent(URL(fileURLWithPath: tool).lastPathComponent).path
                script = script.replacingOccurrences(of: tool, with: replacement)
            }
            let result = await CommandRunner.read("/bin/sh", ["-c", script, "SpotlightBeGone", uuid])
            func count(_ file: String) throws -> Int {
                try String(contentsOf: root.appendingPathComponent(file), encoding: .utf8).split(separator: "\n").count
            }
            return try (result.status, count("actions"), count("queries"))
        }
    }

    func testRenamedDiskAndStartupDataUseOneVerifiedChange() async throws {
        for startup in [false, true] {
            let f = try Fixture(startup: startup)
            if !startup { try f.put("header", f.root.path + "/Data" + f.disk.path) }
            let result = try await f.run([Self.on, Self.on, "Error: unknown indexing state.", Self.off], uuid: Self.uuid.lowercased())
            XCTAssertEqual(result.status, 0)
            XCTAssertEqual(result.actions, 1)
            XCTAssertEqual(result.queries, 4)
        }
    }

    func testDisabledAndUnrecognizedStatesNeverMutate() async throws {
        let f = try Fixture()
        for state in [Self.off, Self.stopped, "Error: unknown indexing state.", "Indexing enabled.\nError: status unavailable"] {
            let result = try await f.run([state])
            XCTAssertEqual(result.actions, 0)
            XCTAssertEqual(result.status, state == Self.off || state == Self.stopped ? 0 : 69)
        }
        let changed = try await f.run([Self.on, Self.stopped])
        XCTAssertEqual(changed.status, 0)
        XCTAssertEqual(changed.actions, 0)
        try f.put("header", "/unexpected")
        let wrongHeader = try await f.run([Self.on, Self.on, Self.off])
        XCTAssertEqual(wrongHeader.status, 69)
        XCTAssertEqual(wrongHeader.actions, 0)
    }

    func testDisconnectedDuplicateAndChangedMount() async throws {
        let f = try Fixture()
        try f.inventory([])
        let absent = try await f.run()
        XCTAssertEqual(absent.status, 0)
        XCTAssertEqual(absent.actions, 0)
        XCTAssertEqual(absent.queries, 0)

        let clone = Disk(device: "disk81s1", path: f.root.path + "/Volumes/Clone")
        try f.inventory([f.disk, clone])
        let ambiguous = try await f.run([Self.on])
        XCTAssertEqual(ambiguous.status, 66)
        XCTAssertEqual(ambiguous.queries, 0)
        try f.inventory([f.disk])
        try f.inventory([f.disk, clone], name: "next.plist")
        let lateClone = try await f.run([Self.on, Self.on, Self.off])
        XCTAssertEqual(lateClone.status, 66)
        XCTAssertEqual(lateClone.actions, 0)

        try f.inventory([f.disk], name: "next.plist")
        try f.info(clone, name: "pinned.plist")
        let changed = try await f.run([Self.on])
        XCTAssertEqual(changed.status, 68)
        XCTAssertEqual(changed.queries, 1)
        XCTAssertEqual(changed.actions, 0)
    }

    func testAlreadyOffPreflightDoesNotEnterTheDisk() async throws {
        let f = try Fixture()
        // The daemon can learn policy from Spotlight even when it cannot enter
        // the reported mount. An enabled result must still pass the pin checks.
        try FileManager.default.removeItem(atPath: f.disk.path)
        let off = try await f.run([Self.stopped])
        XCTAssertEqual(off.status, 0)
        XCTAssertEqual(off.queries, 1)
        XCTAssertEqual(off.actions, 0)
        let blocked = try await f.run([Self.on])
        XCTAssertEqual(blocked.status, 77)
        XCTAssertEqual(blocked.actions, 0)
        let deniedStatus = try await f.run(["Error: Operation not permitted"])
        XCTAssertEqual(deniedStatus.status, 77)
        XCTAssertEqual(deniedStatus.actions, 0)
        try f.put("list.plist", "unreadable inventory")
        let noInventory = try await f.run()
        XCTAssertEqual(noInventory.status, 65)
        XCTAssertEqual(noInventory.queries, 0)
    }

    func testReadbackFailureDeniedUnsupportedAndInvalidIdentifier() async throws {
        let f = try Fixture()
        let failure = try await f.run(Array(repeating: Self.on, count: 5))
        XCTAssertEqual(failure.status, 73)
        XCTAssertEqual(failure.actions, 1)
        XCTAssertEqual(failure.queries, 5)
        try f.put("deny", "")
        let denied = try await f.run([Self.on, Self.on, Self.off])
        XCTAssertEqual(denied.status, 74)
        XCTAssertEqual(denied.actions, 1)
        try f.info(f.disk, name: "device.plist", writable: false)
        let readonly = try await f.run([Self.on])
        XCTAssertEqual(readonly.status, 67)
        XCTAssertEqual(readonly.queries, 0)
        let invalid = try await f.run(uuid: Self.uuid + "' or '1'='1")
        XCTAssertEqual(invalid.status, 64)
        XCTAssertEqual(invalid.actions, 0)
    }
}
