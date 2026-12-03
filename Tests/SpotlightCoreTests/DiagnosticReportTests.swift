import XCTest
@testable import SpotlightCore

final class DiagnosticReportTests: XCTestCase {
    private let versions = DiagnosticReport.Versions(app: "1.2.0 (4)", system: "27.0.1")

    func testReportCoversEverySectionWithoutVolumeIdentifiers() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let volume = Volume(path: "/Volumes/Backup", name: "Backup\ndisk", uuid: "F58D5A71-D4E7-483E-B850-373F8F752411",
                            indexing: .enabled, indexingDetail: "Indexing enabled.", store: .present)
        let unreadable = Volume(path: "/Volumes/Old", name: "Old", uuid: UUID().uuidString,
                                indexing: .unknown, indexingDetail: "mdutil returned no indexing status (exit 1).", store: .unknown)
        let service = ServiceInfo(runtime: "Running", pid: 410, override: "System default", sip: "Enabled",
                                  detail: "launchctl reported state “running”.")
        let snapshot = Snapshot(volumes: [volume, unreadable], service: service, date: now)
        let support = "/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/Metadata.framework/Versions/A/Support/"
        // CPU over a three-second interval: 2.403 s is 80.1% of a core, 0.075 s is 2.5%.
        let sample = CPUSample.delta(from: [], to: [ProcessCPUTime(pid: 1, executable: support + "mdworker_shared", seconds: 2.403),
                                                    ProcessCPUTime(pid: 2, executable: support + "mds", seconds: 0.075)],
                                     over: 3, at: now)
        let rule = RememberedDrive(id: UUID(), name: "Archive", loaded: false, lastExitStatus: 77, requiresApproval: false,
                                   usesDriveMonitor: true)

        let report = DiagnosticReport.text(snapshot: snapshot, rules: [rule], sample: sample, versions: versions, now: now)

        XCTAssertTrue(report.hasPrefix("Spotlight Be Gone 1.2.0 (4)\nmacOS 27.0.1\n"))
        XCTAssertTrue(report.contains("  Runtime: Running (pid 410)\n  Launch policy: System default\n  SIP: Enabled"))
        XCTAssertTrue(report.contains("Spotlight Indexer: 1 process, 80.1%"))
        XCTAssertTrue(report.contains("mds: 1 process, 2.5%"))
        XCTAssertTrue(report.contains("  Backup disk [/Volumes/Backup]\n    Indexing: Enabled\n    Index directory: present"))
        XCTAssertTrue(report.contains("    mdutil returned no indexing status (exit 1)."))
        XCTAssertTrue(report.contains("Archive: loaded: no, last exit: 77"))
        XCTAssertFalse(report.contains("F58D5A71"))
        XCTAssertTrue(report.hasSuffix("\n"))
    }

    func testUnreadStateIsStatedInsteadOfOmitted() {
        let empty = DiagnosticReport.text(snapshot: nil, rules: [], sample: nil, versions: versions)
        XCTAssertTrue(empty.contains("  No status has been read yet."))
        XCTAssertTrue(empty.contains("  No sample has been taken yet."))
        XCTAssertTrue(empty.contains("  No volumes have been read yet."))
        XCTAssertTrue(empty.contains("Remembered drives\n  None\n"))

        let sample = CPUSample.delta(from: [], to: [ProcessCPUTime(pid: 1, executable: "/usr/bin/true", seconds: 0)], over: 3)
        let snapshot = Snapshot(volumes: [], service: ServiceInfo(runtime: "Unknown", pid: nil, override: "Unknown",
                                                                  sip: "Unknown", detail: ""), date: Date())
        let report = DiagnosticReport.text(snapshot: snapshot, rules: [], sample: sample, versions: versions)
        XCTAssertTrue(report.contains("  No tracked Spotlight processes."))
        XCTAssertTrue(report.contains("  No volumes have been read yet."))
    }
}
