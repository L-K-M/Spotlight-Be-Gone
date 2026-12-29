import Foundation
import XCTest
@testable import SpotlightCore

final class RememberedDriveTests: XCTestCase {
    private let id = UUID(uuidString: "083BAC87-F04C-43C4-B1DE-177CC8585D6C")!
    private static let monitor = "/Library/PrivilegedHelperTools/ch.lkmc.SpotlightBeGone.DriveMonitor.app/Contents/MacOS/SpotlightDriveMonitor"

    private func drive(_ path: String, _ uuid: String?, name: String = "A drive") -> Volume {
        Volume(path: path, name: name, uuid: uuid, indexing: .disabled,
               indexingDetail: "Indexing disabled.", store: .present)
    }

    private static func installedPlist(in arguments: [String]) throws -> [String: Any] {
        let encoded = try XCTUnwrap(arguments.last)
        let data = try XCTUnwrap(Data(base64Encoded: encoded))
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
        return try XCTUnwrap(plist as? [String: Any])
    }

    func testInstallKeepsSelectedNamesAndPathsOutOfShellSource() throws {
        let path = "/Volumes/Print $disk ' \" ; $(printf example) [3]"
        XCTAssertTrue(IndexingRules.canRemember(drive(path, id.uuidString)))
        let name = "Archive <&> ' $(printf example)"
        let args = try IndexingRules.installArguments(for: drive(path, id.uuidString, name: name))
        XCTAssertEqual(args.count, 8)
        guard args.count == 8 else { return }
        XCTAssertEqual(Array(args.prefix(2)), ["/bin/sh", "-c"])
        XCTAssertEqual(Array(args[3...6]), ["SpotlightBeGone", "install", id.uuidString.lowercased(), path])
        XCTAssertFalse(args[2].contains(path))
        XCTAssertFalse(args[2].contains(name))
        XCTAssertFalse(args[2].localizedCaseInsensitiveContains(id.uuidString))

        let plist = try Self.installedPlist(in: args)
        let label = try XCTUnwrap(plist["Label"] as? String)
        XCTAssertEqual(label, IndexingRules.label(for: id))
        XCTAssertTrue(label.hasSuffix(id.uuidString.lowercased()))
        XCTAssertEqual(plist["AssociatedBundleIdentifiers"] as? [String], ["ch.lkmc.SpotlightBeGone"])
        XCTAssertEqual(plist["StartOnMount"] as? Bool, true)
        XCTAssertEqual(plist["RunAtLoad"] as? Bool, true)
        XCTAssertGreaterThan(try XCTUnwrap(plist["StartInterval"] as? Int), 0)
        XCTAssertNotEqual(plist["KeepAlive"] as? Bool, true)

        let job = try XCTUnwrap(plist["ProgramArguments"] as? [String])
        XCTAssertEqual(job, [Self.monitor, id.uuidString.lowercased()])
        XCTAssertNil(plist["BundleProgram"])
    }

    func testStartupDiskMapsToItsDataMountAndRemovalNeedsOnlyTheIdentifier() throws {
        let startup = drive("/", id.uuidString)
        XCTAssertTrue(IndexingRules.canRemember(startup))
        let installation = try IndexingRules.installArguments(for: startup)
        XCTAssertEqual(installation.dropFirst(6).first, spotlightMount(for: "/"))
        let removal = IndexingRules.removeArguments(for: id)
        XCTAssertEqual(removal.count, 6)
        XCTAssertEqual(Array(removal.prefix(2)), ["/bin/sh", "-c"])
        XCTAssertEqual(Array(removal.suffix(3)), ["SpotlightBeGone", "remove", id.uuidString.lowercased()])
        XCTAssertEqual(removal.dropFirst(2).first, installation.dropFirst(2).first)
    }

    func testKeepOffIsOfferedOnlyWhereTheRuleCanBeInstalled() {
        for (path, expected) in [("/", true), ("/Volumes/Archive", true), ("/Volumes/Archive/Nested", false),
                                 ("/private/tmp", false), ("/System/Volumes/Data", false)] {
            let volume = drive(path, id.uuidString, name: "Archive")
            XCTAssertEqual(IndexingRules.canRemember(volume), expected, path)
            XCTAssertEqual((try? IndexingRules.installArguments(for: volume)) != nil, expected, path)
        }
        XCTAssertFalse(IndexingRules.canRemember(drive("/Volumes/Archive", nil)))
    }

    func testUnknownAndMalformedIdentifiersCannotInstallARule() {
        let path = "/Volumes/Archive"
        for invalid in [nil, "", "invalid", id.uuidString + "; echo example"] as [String?] {
            let volume = drive(path, invalid)
            XCTAssertFalse(IndexingRules.canRemember(volume))
            XCTAssertThrowsError(try IndexingRules.installArguments(for: volume))
        }
    }

    func testInstallRejectsMountPathsTheMonitorCannotUse() {
        let paths = ["/Other/Archive", "/Volumes", "/Volumes/.", "/Volumes/..",
                     "/Volumes/Archive/Nested", "/Volumes/Line\nbreak", "/Volumes/Tab\tname"]
        for path in paths {
            let volume = drive(path, id.uuidString)
            XCTAssertFalse(IndexingRules.canRemember(volume), path)
            XCTAssertThrowsError(try IndexingRules.installArguments(for: volume), path)
        }
    }

    func testInstallRepairFailedBootstrapAndOfflineRemovalInAnIsolatedDirectory() async throws {
        guard geteuid() != 0 else { throw XCTSkip("This unprivileged fixture must run as an ordinary user.") }
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let jobs = root.appendingPathComponent("jobs", isDirectory: true)
        try manager.createDirectory(at: jobs, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? manager.removeItem(at: root) }

        let mount = "/Volumes/Fixture"
        let disk = drive(mount, id.uuidString, name: "Fixture disk")
        let info = try PropertyListSerialization.data(fromPropertyList: ["VolumeUUID": id.uuidString, "MountPoint": mount],
                                                      format: .xml, options: 0)
        let inventory = root.appendingPathComponent("disk.plist")
        try info.write(to: inventory)
        let args = try IndexingRules.installArguments(for: disk)
        let remove = IndexingRules.removeArguments(for: id)
        let installed = jobs.appendingPathComponent(IndexingRules.label(for: id) + ".plist")
        let loaded = root.appendingPathComponent("loaded")
        let rejectBootstrap = root.appendingPathComponent("fail-next-bootstrap")

        func check(_ arguments: [String], expectedSuccess: Bool = true, line: UInt = #line) async throws {
            let result = try await Self.runIsolatedEdit(arguments, in: root)
            XCTAssertEqual(result.status == 0, expectedSuccess, result.output, line: line)
        }

        try Data().write(to: rejectBootstrap)
        try await check(args, expectedSuccess: false)
        XCTAssertEqual(try manager.contentsOfDirectory(atPath: jobs.path), [])
        XCTAssertFalse(manager.fileExists(atPath: loaded.path))

        try await check(args)
        let saved = try Data(contentsOf: installed)
        XCTAssertTrue(manager.fileExists(atPath: loaded.path))
        try await check(args)
        XCTAssertEqual(try Data(contentsOf: installed), saved)

        // Materialize the previous release's root-owned rule. The mock launchctl never runs its script.
        var legacy = try Self.installedPlist(in: args)
        legacy["ProgramArguments"] = ["/bin/sh", "-c", IndexingRuleProbe.script, "SpotlightBeGone", id.uuidString.lowercased()]
        let previous = try PropertyListSerialization.data(fromPropertyList: legacy, format: .binary, options: 0)
        try previous.write(to: installed)
        try manager.setAttributes([.posixPermissions: 0o644], ofItemAtPath: installed.path)

        // An unsuccessful migration must restore the registered legacy rule; a retry must upgrade it.
        try Data().write(to: rejectBootstrap)
        try await check(args, expectedSuccess: false)
        XCTAssertEqual(try Data(contentsOf: installed), previous)
        XCTAssertTrue(manager.fileExists(atPath: loaded.path))
        try await check(args)
        XCTAssertEqual(try Data(contentsOf: installed), saved)
        XCTAssertTrue(manager.fileExists(atPath: loaded.path))

        // Simulate an unloaded job; installing the same rule must repair registration.
        try manager.removeItem(at: loaded)
        try await check(args)
        XCTAssertTrue(manager.fileExists(atPath: loaded.path))
        try manager.removeItem(at: inventory)
        try await check(remove)
        XCTAssertEqual(try manager.contentsOfDirectory(atPath: jobs.path), [])
        XCTAssertFalse(manager.fileExists(atPath: loaded.path))
        try await check(remove)
    }

    func testListingKeepsHealthyRulesNextToBrokenOnes() async throws {
        let manager = FileManager.default
        let jobs = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: jobs, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: jobs) }

        let other = UUID()
        let installed = try Self.installedPlist(in: IndexingRules.installArguments(for: drive("/Volumes/A", id.uuidString, name: "A drive")))
        func write(_ plist: [String: Any], _ id: UUID) throws {
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
            try data.write(to: jobs.appendingPathComponent(IndexingRules.label(for: id) + ".plist"))
        }
        try write(installed, id)
        var legacy = installed
        legacy["Label"] = IndexingRules.label(for: other)
        legacy["ProgramArguments"] = ["/bin/sh", "-c", IndexingRuleProbe.script, "SpotlightBeGone", other.uuidString.lowercased()]
        try write(legacy, other)
        let corrupt = UUID()
        try Data("not a plist".utf8).write(to: jobs.appendingPathComponent(IndexingRules.label(for: corrupt) + ".plist"))
        let renamed = UUID()
        var mismatch = installed
        mismatch["Label"] = "com.example.other"
        mismatch["Comment"] = "Renamed rule"
        try write(mismatch, renamed)
        try Data().write(to: jobs.appendingPathComponent(IndexingRules.prefix + "not-a-uuid.plist"))
        try Data().write(to: jobs.appendingPathComponent("com.apple.metadata.mds.plist"))

        let rules = try await IndexingRules.read(from: jobs)
        XCTAssertEqual(rules.map(\.name), ["A drive", "A drive", "Renamed rule", "Unreadable rule"])
        let healthy = rules.filter { $0.issue == nil }
        XCTAssertEqual(Set(healthy.map(\.id)), [id, other])
        XCTAssertEqual(rules.first { $0.id == id }?.usesDriveMonitor, true)
        XCTAssertEqual(rules.first { $0.id == other }?.usesDriveMonitor, false)
        XCTAssertEqual(rules.first { $0.id == corrupt }?.name, "Unreadable rule")
        XCTAssertTrue(rules.first { $0.id == corrupt }?.issue?.contains("unreadable") == true)
        XCTAssertEqual(rules.first { $0.id == renamed }?.name, "Renamed rule")
        XCTAssertEqual(rules.first { $0.id == renamed }?.issue, "The saved rule for \(renamed.uuidString) has an unexpected format.")
    }

    private static func runIsolatedEdit(_ arguments: [String], in root: URL) async throws -> CommandResult {
        let original = try XCTUnwrap(arguments.dropFirst(2).first)
        let replacements = [
            ("/Library/LaunchDaemons", "$fixture/jobs"),
            ("/bin/launchctl", "fixture_launchctl"), ("/usr/sbin/diskutil", "fixture_diskutil"),
            ("/usr/sbin/chown", "fixture_chown"), ("/usr/bin/shlock", "fixture_shlock"),
            ("/usr/bin/stat", "fixture_stat")
        ]
        var script = original
        for (production, fake) in replacements {
            guard script.contains(production) else { throw FixtureError.unexpectedProductionScript }
            script = script.replacingOccurrences(of: production, with: fake)
        }
        // The only permissible reference to the real helper is its literal in a shell case pattern.
        // Keep the plist byte-for-byte as generated; the mock bootstrap never executes its program.
        let pattern = Self.monitor + ")"
        let references = script.split(separator: "\n").filter { $0.contains(Self.monitor) }
        guard references.count == 1, references[0].trimmingCharacters(in: .whitespaces) == pattern,
              !script.replacingOccurrences(of: pattern, with: "").contains("/Library/"),
              !script.contains("/usr/bin/mdutil"), !script.contains("/usr/bin/sudo") else {
            throw FixtureError.unexpectedProductionScript
        }
        var input = Array(arguments.dropFirst(4))
        if input.first == "install" {
            input += ["fixture-app", "fixture-app-hash", "arm64"]
        }

        // The real edit script operates only on our temporary directory. Its external system
        // interactions are shell functions. The mock launchctl never executes the generated plist.
        let setup = #"""
        fixture=$1
        shift
        prepare_helper() { [ "$#" = 3 ] && [ "$1" = fixture-app ]; }
        remove_unused_helper() { :; }
        fixture_stat() {
            case "$2" in
                %u) printf '0\n' ;;
                %u:%g:%Lp) printf '0:0:%s\n' "$(/usr/bin/stat -f %Lp "$3")" ;;
                *) /usr/bin/stat "$@" ;;
            esac
        }
        fixture_shlock() { [ "$4" = "$lock" ] && (set -C; echo "$2" > "$lock"); }
        fixture_chown() { [ "$1" = root:wheel ] && [ "$2" = "$tmp" ]; }
        fixture_diskutil() { [ "$1" = info ] && [ "$2" = -plist ] && /bin/cat "$fixture/disk.plist"; }
        fixture_launchctl() {
            case "$1" in
                print)
                    [ "$2" = "$service" ] || return 1
                    [ -f "$fixture/loaded" ] || return 113
                    printf '\tpath = %s\n' "$file" ;;
                bootstrap)
                    [ "$2" = system ] && [ "$3" = "$file" ] && [ -f "$file" ] || return 1
                    if [ -f "$fixture/fail-next-bootstrap" ]; then
                        /bin/rm "$fixture/fail-next-bootstrap"
                        return 1
                    fi
                    : > "$fixture/loaded" ;;
                bootout) [ "$2" = "$service" ] && /bin/rm "$fixture/loaded" ;;
                kickstart) [ "$2" = "$service" ] && [ -f "$fixture/loaded" ] ;;
                *) return 1 ;;
            esac
        }
        """#
        let argv = ["-c", setup + "\n" + script, "SpotlightBeGone", root.path] + input
        return await CommandRunner.read("/bin/sh", argv)
    }

    private enum FixtureError: Error { case unexpectedProductionScript }

    func testRegisteredIdleJobAndLastExecutionStatusAreIndependent() {
        func status(_ lastExit: String, state: String = "not running") -> (loaded: Bool, lastExitStatus: Int32?) {
            let record = """
            system/\(IndexingRules.label(for: id)) = {
            \tstate = \(state)
            \tlast exit code = \(lastExit)
            }
            """
            return IndexingRules.jobStatus(CommandResult(status: 0, output: record))
        }

        let idle = status("0")
        XCTAssertTrue(idle.loaded)
        XCTAssertEqual(idle.lastExitStatus, 0)
        let failed = status("1", state: "waiting")
        XCTAssertTrue(failed.loaded)
        XCTAssertEqual(failed.lastExitStatus, 1)
        XCTAssertEqual(status("69: EX_UNAVAILABLE").lastExitStatus, 69)
        let firstRun = status("(never exited)", state: "running")
        XCTAssertTrue(firstRun.loaded)
        XCTAssertNil(firstRun.lastExitStatus)
        let signalled = IndexingRules.jobStatus(CommandResult(status: 0, output: "\tlast terminating signal = Terminated: 15"))
        XCTAssertTrue(signalled.loaded)
        XCTAssertEqual(signalled.lastExitStatus, -1)
        let nested = IndexingRules.jobStatus(CommandResult(status: 0, output: "\t\tlast exit code = 99"))
        XCTAssertNil(nested.lastExitStatus)
        let missing = IndexingRules.jobStatus(CommandResult(status: 113, output: "Could not find service"))
        XCTAssertFalse(missing.loaded)
        XCTAssertNil(missing.lastExitStatus)
    }
}
