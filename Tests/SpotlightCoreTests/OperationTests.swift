import Foundation
import XCTest
@testable import SpotlightCore

final class OperationTests: XCTestCase {
    private let diskID = "F58D5A71-D4E7-483E-B850-373F8F752411"
    private let ok = CommandResult(status: 0, output: "")

    private func disk(path: String = "/Volumes/Test", indexing: IndexingState = .unknown,
                      store: StoreState = .unknown) -> Volume {
        Volume(path: path, name: "Test disk", uuid: diskID,
               indexing: indexing, indexingDetail: "", store: store)
    }

    private func snapshot(_ volumes: [Volume] = [], runtime: String = "Unknown",
                          policy: String = "Unknown") -> Snapshot {
        let service = ServiceInfo(runtime: runtime, pid: nil, override: policy, sip: "Enabled", detail: "")
        return Snapshot(volumes: volumes, service: service, date: Date())
    }

    func testVolumeActionsPassOnlyTheirAllowedFlagsAndKeepThePathOutOfShellSource() throws {
        let path = "/Volumes/My '$disk'\n$(echo injected);\"quoted\""
        let actions: [(OperationKind, [String])] = [
            (.startIndexing, ["-i", "on"]), (.stopIndexing, ["-i", "off"]),
            (.stopSearching, ["-d"]), (.eraseIndex, ["-X"]), (.rebuildIndex, ["-E"])
        ]
        for (kind, flags) in actions {
            let args = try OperationRequest(kind, volume: disk(path: path)).authorizedArguments()
            XCTAssertEqual(Array(args.prefix(2)), ["/bin/sh", "-c"])
            let script = try XCTUnwrap(args.dropFirst(2).first)
            XCTAssertFalse(script.contains(path))
            XCTAssertTrue(script.contains(OperationRequest.mountGuard))
            XCTAssertEqual(script.contains(OperationRequest.indexingGuard), kind == .eraseIndex || kind == .rebuildIndex)
            XCTAssertEqual(Array(args.dropFirst(3)), ["SpotlightBeGone", path, diskID] + flags)
        }
    }

    func testRememberingADriveNeedsAVerifiedChangeAndReportsASkip() {
        let stop = OperationRequest(.stopIndexing, volume: disk())
        XCTAssertEqual(stop.rememberFollowUp(requested: true, outcome: .verified), .install)
        XCTAssertEqual(stop.rememberFollowUp(requested: true, outcome: .cancelled), .none)
        for outcome in [OperationOutcome.unconfirmed, .failed, .requested] {
            guard case .skipped(let reason) = stop.rememberFollowUp(requested: true, outcome: outcome) else {
                return XCTFail("A requested rule must not be dropped silently after \(outcome.rawValue).")
            }
            XCTAssertTrue(reason.hasPrefix("Not remembered:"), reason)
            XCTAssertLessThanOrEqual(reason.count, 110, "The banner shows two lines at the minimum window width.")
        }
        for outcome in [OperationOutcome.verified, .unconfirmed, .failed, .cancelled, .requested] {
            XCTAssertEqual(stop.rememberFollowUp(requested: false, outcome: outcome), .none)
            XCTAssertEqual(OperationRequest(.startIndexing, volume: disk()).rememberFollowUp(requested: true, outcome: outcome), .none)
            XCTAssertEqual(OperationRequest(.stopIndexing).rememberFollowUp(requested: true, outcome: outcome), .none)
        }
    }

    func testDestructiveStyleIsReservedForErasingOrMacWideActions() {
        let destructive: Set<OperationKind> = [.eraseIndex, .rebuildIndex, .unloadService, .disableService]
        let reversible: Set<OperationKind> = [.stopIndexing, .startIndexing, .stopSearching, .loadService, .enableService]
        XCTAssertEqual(destructive.union(reversible), Set(OperationKind.allCases), "Classify every action.")
        for kind in destructive { XCTAssertTrue(kind.destructive, kind.rawValue) }
        for kind in reversible { XCTAssertFalse(kind.destructive, kind.rawValue) }
    }

    func testAdministratorPromptNamesTheActionAndTarget() {
        let startup = Volume(path: "/", name: "Macintosh HD", uuid: diskID, indexing: .enabled,
                             indexingDetail: "", store: .present)
        XCTAssertEqual(OperationRequest(.stopIndexing, volume: startup).authorizationPrompt,
                       "Spotlight Be Gone wants to turn off Spotlight indexing on “Macintosh HD”.")
        XCTAssertEqual(OperationRequest(.unloadService).authorizationPrompt,
                       "Spotlight Be Gone wants to unload the Spotlight metadata service for this Mac.")
        for kind in OperationKind.allCases {
            let volume = kind.mdutilFlags == nil ? nil : startup
            let prompt = OperationRequest(kind, volume: volume).authorizationPrompt
            XCTAssertTrue(prompt.hasPrefix("Spotlight Be Gone wants to "), prompt)
            XCTAssertNotEqual(prompt, "Spotlight Be Gone wants to change a system setting.")
        }
    }

    func testAdministratorPromptKeepsAVolumeNameOnOneBoundedLine() {
        XCTAssertEqual(OperationRequest.displayName("Line\none\tand\u{7}bell"), "Line one and bell")
        let long = OperationRequest.displayName(String(repeating: "x", count: 200))
        XCTAssertEqual(long.count, 60)
        XCTAssertTrue(long.hasSuffix("…"))
    }

    func testExternalVolumeSelectionAcceptsOnlyTheSelectedMount() {
        let target = "/Volumes/Léa’s backup"
        XCTAssertTrue(VolumeAccess.matches(URL(fileURLWithPath: target), path: target))
        XCTAssertTrue(VolumeAccess.matches(URL(fileURLWithPath: "/System/Volumes/Data" + target), path: target))
        XCTAssertFalse(VolumeAccess.matches(URL(fileURLWithPath: target + "/Nested"), path: target))
        XCTAssertFalse(VolumeAccess.matches(URL(fileURLWithPath: target + "-2"), path: target))
    }

    func testRootRequirementIncludesMdutilErrorsWithSuccessfulExit() {
        XCTAssertTrue(CommandResult(status: 0, output: "/Volumes/Backup:\n Error: unable to perform operation.  Try as root.  (-1)").requiresRoot)
        XCTAssertTrue(CommandResult(status: 1, output: "Must be root to run this command").requiresRoot)
        for message in ["Indexing disabled.", "Error: could not resolve path.", "The volume at this path has changed.", "/Volumes/Try as root:"] {
            XCTAssertFalse(CommandResult(status: 1, output: message).requiresRoot)
        }
    }

    func testCancelledDiskAccessAndConfirmationSize() {
        let size = IndexSizeReading.measured(bytes: 8192, at: Date())
        let request = OperationRequest(.eraseIndex, volume: disk(), indexSize: size)
        XCTAssertEqual(request.indexSize?.bytes, 8192)
        let cancel = CommandResult(status: -128, output: "Disk selection was cancelled.")
        XCTAssertEqual(request.outcome(for: cancel, snapshot: snapshot()), .cancelled)
    }

    func testARefusingPasswordHelperIsAFailureNotACancellation() {
        let refused = CommandResult(status: 1, output: "/Volumes/X:\nSpotlight Be Gone password helper: this request did not come from the packaged app's sudo.\nsudo: no password was provided")
        let mapped = CommandRunner.sudoAuthentication(refused)
        XCTAssertEqual(mapped.status, -1)
        XCTAssertTrue(mapped.output.contains("did not come from the packaged app's sudo. Open the packaged Spotlight Be Gone app"))
        let request = OperationRequest(.stopIndexing, volume: disk())
        XCTAssertEqual(request.outcome(for: mapped, snapshot: snapshot()), .failed)

        let silent = CommandRunner.sudoAuthentication(CommandResult(status: 1, output: "sudo: no password was provided"))
        XCTAssertEqual(silent.status, -128)
        XCTAssertEqual(request.outcome(for: silent, snapshot: snapshot()), .cancelled)
        for untouched in [CommandResult(status: 0, output: "/Volumes/Test:\n\tIndexing disabled."),
                          CommandResult(status: 1, output: "mdutil: Error: something else")] {
            XCTAssertEqual(CommandRunner.sudoAuthentication(untouched).status, untouched.status)
            XCTAssertEqual(CommandRunner.sudoAuthentication(untouched).output, untouched.output)
        }
    }

    func testInvalidTargetCannotProduceAnAuthorizedCommand() {
        for id in [nil, "invalid"] as [String?] {
            let volume = Volume(path: "/Volumes/Example", name: "Example", uuid: id,
                                indexing: .disabled, indexingDetail: "", store: .present)
            XCTAssertThrowsError(try OperationRequest(.eraseIndex, volume: volume).authorizedArguments())
        }
        XCTAssertThrowsError(try OperationRequest(.eraseIndex).authorizedArguments())
        XCTAssertThrowsError(try OperationRequest(.eraseIndex, volume: disk(path: "../Test")).authorizedArguments())
    }

    func testServiceActionsAreScopedToTheMetadataDaemon() throws {
        let label = "system/com.apple.metadata.mds"
        let actions: [(OperationKind, [String])] = [
            (.unloadService, ["bootout", label]),
            (.loadService, ["bootstrap", "system", "/System/Library/LaunchDaemons/com.apple.metadata.mds.plist"]),
            (.disableService, ["disable", label]), (.enableService, ["enable", label])
        ]
        for (kind, args) in actions {
            XCTAssertEqual(try OperationRequest(kind).authorizedArguments(), ["/bin/launchctl"] + args)
            XCTAssertThrowsError(try OperationRequest(kind, volume: disk()).authorizedArguments())
        }
    }

    func testMountGuardChecksThePhysicalTargetAndVolumeIdentity() async throws {
        let root = URL(fileURLWithPath: "/", isDirectory: true)
        let uuid = try XCTUnwrap(root.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString)
        let startup = Volume(path: "/", name: "Startup disk", uuid: uuid, indexing: .unknown, indexingDetail: "", store: .unknown)
        let request = OperationRequest(.eraseIndex, volume: startup)
        let selection = try request.authorizedArguments()
        // Execute only the read-only guard. The harmless final printf marks acceptance.
        let script = OperationRequest.mountGuard + "\nprintf '%s' accepted"
        func check(_ path: String, uuid: String) async -> CommandResult {
            await CommandRunner.read("/bin/sh", ["-c", script, "test-guard", path, uuid])
        }
        let accepted = await check(request.targetPath, uuid: selection[5])
        XCTAssertEqual(accepted.status, 0, accepted.output)
        XCTAssertEqual(accepted.output, "accepted")
        let replaced = await check(request.targetPath, uuid: UUID().uuidString)
        XCTAssertNotEqual(replaced.status, 0)
        let subdirectory = await check("/private/tmp", uuid: selection[5])
        XCTAssertNotEqual(subdirectory.status, 0)
    }

    func testEraseRequiresDisabledIndexingAndRebuildRequiresEnabledIndexing() async {
        // Supply deterministic mdutil -s output in memory. The fixture has no write operation.
        let script = """
        set -eu
        volume="$2"
        report="$3"
        fail() { echo "$1" >&2; exit 1; }
        fixture_status() {
            [ "$#" = 2 ] && [ "$1" = -s ] && [ "$2" = "$volume" ] || return 1
            printf '%s:\\n\\t%s\\n' "$volume" "$report"
        }
        """ + "\n" + OperationRequest.indexingGuard.replacingOccurrences(of: "/usr/bin/mdutil", with: "fixture_status")
            + "\nprintf '%s' accepted"
        let cases = [
            ("Indexing enabled.", false, true), ("Indexing and searching enabled.", false, true),
            ("Indexing disabled.", true, false), ("Indexing and searching disabled.", true, false),
            ("Error: unknown indexing state.", false, false),
            ("Error: failed to inspect volume\nIndexing disabled.", false, false)
        ]
        for (state, mayErase, mayRebuild) in cases {
            for (flag, allowed) in [("-X", mayErase), ("-E", mayRebuild)] {
                let result = await CommandRunner.read("/bin/sh", ["-c", script, "guard", flag, "/Volumes/Test", state])
                XCTAssertEqual(result.status == 0, allowed, "\(flag), \(state), \(result.output)")
            }
        }
    }

    func testVerificationUsesObservedStateAndVolumeIdentity() {
        let observed = disk(indexing: .searchDisabled, store: .absent)
        let snap = snapshot([observed])
        for kind in [OperationKind.stopIndexing, .stopSearching, .eraseIndex] {
            XCTAssertEqual(OperationRequest(kind, volume: disk()).outcome(for: ok, snapshot: snap), .verified)
        }
        XCTAssertEqual(OperationRequest(.startIndexing, volume: disk()).outcome(for: ok, snapshot: snap), .unconfirmed)
        XCTAssertEqual(OperationRequest(.startIndexing, volume: disk()).outcome(
            for: ok, snapshot: snapshot([disk(indexing: .enabled)])), .verified)
        XCTAssertEqual(OperationRequest(.eraseIndex, volume: disk()).outcome(for: ok, snapshot: snapshot([disk()])), .unconfirmed)

        let replacement = Volume(path: observed.path, name: observed.name, uuid: UUID().uuidString,
                                 indexing: observed.indexing, indexingDetail: "", store: observed.store)
        let request = OperationRequest(.eraseIndex, volume: disk())
        XCTAssertEqual(request.outcome(for: ok, snapshot: snapshot([replacement])), .unconfirmed)
        XCTAssertEqual(request.outcome(for: ok, snapshot: snapshot()), .unconfirmed)

        let rebuild = OperationRequest(.rebuildIndex, volume: disk())
        XCTAssertEqual(rebuild.outcome(for: ok, snapshot: snapshot([disk(indexing: .enabled)])), .requested)
        XCTAssertEqual(rebuild.outcome(for: ok, snapshot: snapshot([replacement])), .unconfirmed)
    }

    func testServiceVerificationSeparatesRuntimeAndLaunchPolicy() {
        let runningDisabled = snapshot(runtime: "Running", policy: "Disabled")
        XCTAssertEqual(OperationRequest(.disableService).outcome(for: ok, snapshot: runningDisabled), .verified)
        XCTAssertEqual(OperationRequest(.unloadService).outcome(for: ok, snapshot: runningDisabled), .unconfirmed)
        let unloadedEnabled = snapshot(runtime: "Unloaded", policy: "Enabled")
        XCTAssertEqual(OperationRequest(.enableService).outcome(for: ok, snapshot: unloadedEnabled), .verified)
        XCTAssertEqual(OperationRequest(.unloadService).outcome(for: ok, snapshot: unloadedEnabled), .verified)
        XCTAssertEqual(OperationRequest(.loadService).outcome(for: ok, snapshot: unloadedEnabled), .unconfirmed)
        XCTAssertEqual(OperationRequest(.loadService).outcome(for: ok, snapshot: snapshot(runtime: "Loaded")), .verified)
        XCTAssertEqual(OperationRequest(.disableService).outcome(for: ok, snapshot: snapshot()), .unconfirmed)
    }

    func testCommandDiagnosticsAndCancellationTakePrecedenceOverObservedState() {
        let request = OperationRequest(.eraseIndex, volume: disk())
        let absent = snapshot([disk(store: .absent)])
        let denied = CommandResult(status: 1, output: "Operation not permitted")
        XCTAssertEqual(request.outcome(for: denied, snapshot: absent), .failed)
        for output in ["Must be root to run this command", "Could not resolve path /Volumes/Test", "/Volumes/Test:\n Error: failed to remove index"] {
            XCTAssertEqual(request.outcome(for: CommandResult(status: 0, output: output), snapshot: absent), .failed)
        }
        let cancelled = CommandResult(status: 1, output: "execution error: User canceled. (-128)")
        XCTAssertEqual(request.outcome(for: cancelled, snapshot: absent), .cancelled)
    }
}
