import XCTest
@testable import SpotlightCore

final class StatusTests: XCTestCase {
    func testPerVolumePolicyRecognizesCompleteStatusLines() {
        let path = "/System/Volumes/Data/Volumes/Drive with spaces:\n\t"
        XCTAssertEqual(StatusProbe.indexingStatus(code: 0, output: path + "Indexing enabled. \n").state, .enabled)
        XCTAssertEqual(StatusProbe.indexingStatus(code: 0, output: path + "Indexing disabled.").state, .disabled)
        XCTAssertEqual(StatusProbe.indexingStatus(code: 0, output: path + "Indexing and searching disabled.").state, .searchDisabled)
        XCTAssertEqual(StatusProbe.indexingStatus(code: 0, output: path + "Spotlight server is disabled.").state, .serverOff)
        XCTAssertEqual(StatusProbe.indexingStatus(code: 0, output: "Spotlight server is disabled.").state, .serverOff)
        XCTAssertEqual(StatusProbe.indexingStatus(code: 1, output: "Spotlight server is disabled.").state, .unknown)
        XCTAssertEqual(StatusProbe.indexingStatus(code: 0, output: "Error: unknown indexing state.").state, .unknown)
        XCTAssertEqual(StatusProbe.indexingStatus(code: 0, output: "Must be root to run this command").state, .unknown)
        XCTAssertEqual(StatusProbe.indexingStatus(code: 1, output: path + "Indexing enabled.").state, .unknown)
    }

    func testSingleVolumeReportRequiresOneMatchingStanza() {
        let target = "/Volumes/Backup disk"
        func status(_ output: String, code: Int32 = 0) -> IndexingState {
            StatusProbe.singleIndexingStatus(CommandResult(status: code, output: output), target: target).state
        }
        XCTAssertEqual(status("/Volumes/Backup disk:\n\tIndexing enabled."), .enabled)
        XCTAssertEqual(status("/System/Volumes/Data/Volumes/Backup disk:\n\tIndexing disabled. "), .disabled)
        XCTAssertEqual(status("/Volumes/Backup disk 2:\n\tIndexing enabled."), .unknown)
        XCTAssertEqual(status("Indexing enabled."), .unknown)
        XCTAssertEqual(status("/Volumes/Backup disk:\n\tIndexing enabled.\n/Volumes/Other:"), .unknown)
        XCTAssertEqual(status("/Volumes/Backup disk:\n/Volumes/Backup disk:\n\tIndexing enabled."), .unknown)
        XCTAssertEqual(status("/Volumes/Backup disk:\n\tIndexing enabled.", code: 1), .unknown)
        // This message is about the whole service, so mdutil may print it without a path.
        XCTAssertEqual(status("Spotlight server is disabled."), .serverOff)
        XCTAssertEqual(status("/Volumes/Backup disk:\n\tSpotlight server is disabled."), .serverOff)
        XCTAssertEqual(status("/Volumes/Other:\n\tSpotlight server is disabled."), .unknown)
        XCTAssertEqual(status("Spotlight server is disabled.", code: 1), .unknown)
        let failure = CommandResult(status: -1, output: "The status check timed out.")
        XCTAssertEqual(StatusProbe.singleIndexingStatus(failure, target: target).detail, failure.output)
    }

    func testBulkReportUsesExactMountedPathsAndDistinctStartupStanzas() {
        let report = """
        /:
        \tIndexing enabled.
        /System/Volumes/Data:
        \tIndexing and searching disabled.
        /System/Volumes/Data/Volumes/Backup disk:
        \tIndexing disabled.
        /Volumes/Backup disk 2:
        \tIndexing enabled.
        /Volumes/Backup disk 3:
        \tSpotlight server is disabled.
        /System/Volumes/Preboot:
        \tIndexing enabled.
        """
        let mounts: Set<String> = ["/", "/System/Volumes/Data", "/Volumes/Backup disk", "/Volumes/Backup disk 2", "/Volumes/Backup disk 3",
                                   "/Volumes/Backup"]
        let statuses = StatusProbe.bulkIndexingStatuses(CommandResult(status: 0, output: report), mountPaths: mounts)
        XCTAssertEqual(statuses["/"]?.state, .enabled)
        XCTAssertEqual(statuses["/System/Volumes/Data"]?.state, .searchDisabled)
        XCTAssertEqual(statuses["/Volumes/Backup disk"]?.state, .disabled)
        XCTAssertEqual(statuses["/Volumes/Backup disk 2"]?.state, .enabled)
        XCTAssertEqual(statuses["/Volumes/Backup disk 3"]?.state, .serverOff)
        XCTAssertNil(statuses["/Volumes/Backup"])
        XCTAssertNil(statuses["/System/Volumes/Preboot"])
    }

    func testBulkReportIsolatesErrorsAndRejectsAmbiguousOrMultilineNames() {
        let report = """
        /Volumes/A:
        \tIndexing enabled.
        /Volumes/B:
        \tError: unknown indexing state.
        /Volumes/C:
        \tIndexing enabled.
        /System/Volumes/Data/Volumes/C:
        \tIndexing disabled.
        """
        let mounts: Set<String> = ["/Volumes/A", "/Volumes/B", "/Volumes/C"]
        let result = CommandResult(status: 0, output: report)
        let statuses = StatusProbe.bulkIndexingStatuses(result, mountPaths: mounts)
        XCTAssertEqual(statuses["/Volumes/A"]?.state, .enabled)
        XCTAssertNil(statuses["/Volumes/B"])
        XCTAssertNil(statuses["/Volumes/C"])
        XCTAssertTrue(StatusProbe.bulkIndexingStatuses(result, mountPaths: mounts.union(["/Volumes/line\nbreak"])).isEmpty)
        XCTAssertTrue(StatusProbe.bulkIndexingStatuses(CommandResult(status: 0, output: "/Volumes/A\nfragment:\n\tIndexing enabled."), mountPaths: mounts).isEmpty)
        XCTAssertTrue(StatusProbe.bulkIndexingStatuses(CommandResult(status: -1, output: "timed out"), mountPaths: mounts).isEmpty)
    }

    func testServiceRuntimeUsesTheTopLevelProperties() {
        let output = """
        system/com.apple.metadata.mds = {
            state = running
            pid = 410
            nested = {
                state = inactive
                pid = 998
            }
        }
        """
        let running = StatusProbe.serviceRuntime(code: 0, output: output)
        XCTAssertEqual(running.state, "Running")
        XCTAssertEqual(running.pid, 410)
        XCTAssertEqual(StatusProbe.serviceRuntime(code: 0, output: output.replacingOccurrences(of: "state = running", with: "state = waiting")).state, "Loaded")
        XCTAssertEqual(StatusProbe.serviceRuntime(code: 113, output: "Could not find service \"com.apple.metadata.mds\" in domain for system").state, "Unloaded")
        XCTAssertEqual(StatusProbe.serviceRuntime(code: 1, output: "Operation not permitted").state, "Unknown")
        XCTAssertEqual(StatusProbe.serviceRuntime(code: 0, output: "").state, "Unknown")
    }

    func testOverrideDistinguishesDefaultFromAnUnreadableList() {
        func overrideWith(_ line: String) -> String {
            StatusProbe.serviceOverride(code: 0, output: "disabled services = {\n\t\(line)\n}").state
        }
        XCTAssertEqual(overrideWith("\"com.apple.metadata.mds\" => disabled"), "Disabled")
        XCTAssertEqual(overrideWith("\"com.apple.metadata.mds\" => false"), "Enabled")
        XCTAssertEqual(overrideWith("\"com.apple.metadata.mds.index\" => disabled"), "System default")
        XCTAssertEqual(overrideWith("\"com.apple.metadata.mds\" => undecodable"), "Unknown")
        XCTAssertEqual(StatusProbe.serviceOverride(code: 0, output: "disabled services = {\n").state, "Unknown")
        XCTAssertEqual(StatusProbe.serviceOverride(code: 5, output: "").state, "Unknown")
    }

    func testCustomSIPAndFailedChecksStayDistinct() {
        XCTAssertEqual(StatusProbe.sipState(code: 0, output: "System Integrity Protection status: enabled."), "Enabled")
        XCTAssertEqual(StatusProbe.sipState(code: 0, output: "System Integrity Protection status: disabled."), "Disabled")
        XCTAssertEqual(StatusProbe.sipState(code: 0, output: "System Integrity Protection status: unknown (Custom Configuration).\nDebugging Restrictions: disabled"), "Custom")
        XCTAssertEqual(StatusProbe.sipState(code: 1, output: "System Integrity Protection status: disabled."), "Unknown")
    }

    func testMissingMountCannotBeReportedAsAnAbsentIndex() async {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        let missing = await StatusProbe.storeState(volumePath: path)
        let ordinaryDirectory = await StatusProbe.storeState(volumePath: "/private/tmp")
        XCTAssertEqual(missing, .unknown)
        XCTAssertEqual(ordinaryDirectory, .unknown)
    }

    func testStoreMetadataRequiresTheRightEntryOnTheRightDevice() {
        let child = "/Volumes/Backup HD/.Spotlight-V100"
        func state(_ status: Int32, _ output: String) -> StoreState {
            StatusProbe.storeState(from: CommandResult(status: status, output: output), child: child, device: 9)
        }
        XCTAssertEqual(state(0, "Directory 9"), .present)
        XCTAssertEqual(state(0, "Directory 19"), .unknown)
        XCTAssertEqual(state(0, "Symbolic Link 9"), .unknown)
        XCTAssertEqual(state(1, "stat: \(child): stat: No such file or directory"), .absent)
        XCTAssertEqual(state(1, "stat: /different: stat: No such file or directory"), .unknown)
        XCTAssertEqual(state(1, "stat: \(child): stat: Operation not permitted"), .unknown)
        XCTAssertEqual(state(-1, "The status check timed out."), .unknown)
    }

    func testSlowReadReturnsByItsDeadline() async {
        // The descendant would leave a marker if only the wrapper shell stopped.
        let marker = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: marker) }
        let script = #"trap '' TERM; (sleep 0.4; touch "$1") & wait"#
        let started = ContinuousClock.now
        let result = await CommandRunner.read("/bin/sh", ["-c", script, "test", marker.path], timeout: 0.1)
        XCTAssertLessThan(started.duration(to: .now), .seconds(2))
        XCTAssertNotEqual(result.status, 0)
        XCTAssertTrue(result.output.contains("timed out"))
        try? await Task.sleep(for: .milliseconds(450))
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
    }
}
