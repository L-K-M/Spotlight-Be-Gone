import Foundation

public func spotlightMount(for path: String) -> String {
    path == "/" && FileManager.default.fileExists(atPath: "/System/Volumes/Data")
        ? "/System/Volumes/Data" : path
}

public enum OperationKind: String, CaseIterable, Codable, Sendable {
    case stopIndexing = "Turn off indexing"
    case startIndexing = "Turn on indexing"
    case stopSearching = "Disable Spotlight searches"
    case eraseIndex = "Remove index"
    case rebuildIndex = "Rebuild index"
    case unloadService = "Unload service"
    case loadService = "Load service"
    case disableService = "Disable launch policy"
    case enableService = "Enable launch policy"

    public var explanation: String {
        switch self {
        case .stopIndexing: return "Stop updating the file index on this volume. Finder and apps that use Spotlight may return incomplete results."
        case .startIndexing: return "Allow Spotlight to search and index this volume again. macOS may start building an index in the background."
        case .stopSearching: return "Disable Spotlight searches on this volume. Turn indexing on again to restore searches."
        case .eraseIndex: return "Delete the Spotlight index directory on this volume. Your files stay on disk. macOS can recreate the index after a restart, remount, or change to indexing."
        case .rebuildIndex: return "Erase the current index and ask macOS to build it again. Search results may be incomplete while indexing runs."
        case .unloadService: return "Unload the metadata service for the entire Mac. Spotlight and apps that use its indexes can lose access across all volumes."
        case .loadService: return "Register the metadata service with launchd so macOS can run it again."
        case .disableService: return "Set a persistent override that prevents launchd from loading the metadata service. Unloading its current session is a separate action."
        case .enableService: return "Allow launchd to load the metadata service across restarts. Use Load service to register it now if needed."
        }
    }

    /// Reserved for actions that erase data or change Spotlight for the whole Mac.
    /// Turning indexing or searches off on one volume is reversible.
    public var destructive: Bool {
        switch self {
        case .eraseIndex, .rebuildIndex, .unloadService, .disableService: return true
        case .stopIndexing, .startIndexing, .stopSearching, .loadService, .enableService: return false
        }
    }

    var mdutilFlags: [String]? {
        switch self {
        case .stopIndexing: return ["-i", "off"]
        case .startIndexing: return ["-i", "on"]
        case .stopSearching: return ["-d"]
        case .eraseIndex: return ["-X"]
        case .rebuildIndex: return ["-E"]
        default: return nil
        }
    }

    var launchctlArguments: [String]? {
        let service = "system/com.apple.metadata.mds"
        switch self {
        case .unloadService: return ["bootout", service]
        case .loadService: return ["bootstrap", "system", "/System/Library/LaunchDaemons/com.apple.metadata.mds.plist"]
        case .disableService: return ["disable", service]
        case .enableService: return ["enable", service]
        default: return nil
        }
    }
}

public struct OperationRequest: Identifiable, Codable, Sendable {
    public let id = UUID()
    public let kind: OperationKind
    public let volume: Volume?

    public let indexSize: IndexSizeReading?

    public init(_ kind: OperationKind, volume: Volume? = nil, indexSize: IndexSizeReading? = nil) {
        self.indexSize = indexSize
        self.kind = kind
        self.volume = volume
    }

    // The identity is per request and never travels with a saved log entry.
    private enum CodingKeys: String, CodingKey { case kind, volume, indexSize }

    public var targetName: String { volume?.name ?? "This Mac" }
    public var targetPath: String { volume.map { spotlightMount(for: $0.path) } ?? "system/com.apple.metadata.mds" }

    private static func shellQuoted(_ argument: String) -> String {
        "'" + argument.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// The sentence macOS shows in its administrator dialog. It names the action and
    /// the target, so the user knows what the password authorizes.
    public var authorizationPrompt: String {
        let disk = "“" + Self.displayName(targetName) + "”"
        switch kind {
        case .stopIndexing: return "Spotlight Be Gone wants to turn off Spotlight indexing on \(disk)."
        case .startIndexing: return "Spotlight Be Gone wants to turn on Spotlight indexing on \(disk)."
        case .stopSearching: return "Spotlight Be Gone wants to disable Spotlight searches on \(disk)."
        case .eraseIndex: return "Spotlight Be Gone wants to remove the Spotlight index on \(disk)."
        case .rebuildIndex: return "Spotlight Be Gone wants to rebuild the Spotlight index on \(disk)."
        case .unloadService: return "Spotlight Be Gone wants to unload the Spotlight metadata service for this Mac."
        case .loadService: return "Spotlight Be Gone wants to load the Spotlight metadata service."
        case .disableService: return "Spotlight Be Gone wants to stop the Spotlight metadata service from loading, including after a restart."
        case .enableService: return "Spotlight Be Gone wants to allow the Spotlight metadata service to load."
        }
    }

    // Volume names may contain line breaks or control characters. Keep the name on
    // one line in the dialog and bound its length.
    static func displayName(_ name: String) -> String {
        let separators = CharacterSet.controlCharacters.union(.newlines)
        let words = name.components(separatedBy: separators).filter { !$0.isEmpty }.joined(separator: " ")
        return words.count > 60 ? String(words.prefix(59)) + "…" : words
    }

    public var preview: String {
        if let flags = kind.mdutilFlags {
            return (["/usr/bin/mdutil"] + flags + [Self.shellQuoted(targetPath)]).joined(separator: " ")
        }
        return (["/bin/launchctl"] + (kind.launchctlArguments ?? [])).joined(separator: " ")
    }

    // The selection can become stale while the password prompt is on screen. Validate the
    // mount point and filesystem UUID inside the authorized process before invoking mdutil.
    // User-controlled strings are passed as positional arguments, never as shell source.
    static let mountGuard = #"""
    set -eu
    export LC_ALL=C PATH=/usr/bin:/bin:/usr/sbin:/sbin
    volume=$1
    expected=$2
    shift 2
    fail() { echo "$1" >&2; exit 1; }
    cd -P "$volume" || fail "The selected volume is no longer mounted."
    info=$(/usr/sbin/diskutil info -plist "$volume") || fail "Could not identify the mounted volume."
    mount=$(printf '%s' "$info" | /usr/bin/plutil -extract MountPoint raw -)
    uuid=$(printf '%s' "$info" | /usr/bin/plutil -extract VolumeUUID raw - | /usr/bin/tr '[:lower:]' '[:upper:]')
    [ "$mount" = "$volume" ] && [ "$uuid" = "$expected" ] || fail "The volume at this path has changed. Refresh and select it again."
    """#

    static let indexingGuard = #"""
    status=$(/usr/bin/mdutil -s "$volume") || fail "Could not check indexing on this volume."
    state=$(printf '%s\n' "$status" | /usr/bin/awk '
        NR == 1 && /^\/.*:$/ { next }
        NF {
            sub(/^[[:space:]]+/, ""); sub(/[[:space:]]+$/, "")
            state = $0; lines++
        }
        END { if (lines == 1) print state }
    ')
    case "$1:$state" in
        "-X:Indexing disabled."|"-X:Indexing and searching disabled."|"-E:Indexing enabled."|"-E:Indexing and searching enabled.") ;;
        -X:*) fail "Turn off indexing and refresh before removing this index." ;;
        -E:*) fail "Turn on indexing and refresh before rebuilding this index." ;;
    esac
    """#

    func authorizedArguments() throws -> [String] {
        if let flags = kind.mdutilFlags {
            guard let volume, let uuid = volume.uuid.flatMap(UUID.init(uuidString:)) else {
                throw RequestError("A volume identifier is required to verify the selected disk.")
            }
            guard volume.path.hasPrefix("/"), !volume.path.utf8.contains(0) else {
                throw RequestError("Invalid mount path.")
            }
            var script = Self.mountGuard + "\n"
            if kind == .eraseIndex || kind == .rebuildIndex { script += Self.indexingGuard + "\n" }
            script += #"exec /usr/bin/mdutil "$@" "$volume""#
            return ["/bin/sh", "-c", script, "SpotlightBeGone", targetPath, uuid.uuidString] + flags
        }
        guard volume == nil, let arguments = kind.launchctlArguments else { throw RequestError("Invalid service action.") }
        return ["/bin/launchctl"] + arguments
    }

    public func run() async -> CommandResult {
        do {
            let args = try authorizedArguments()
            if let volume, volume.path != "/" {
                return await CommandRunner.authorizeDisk(volume, arguments: args, action: kind.rawValue,
                                                         tryAsOwner: kind == .stopIndexing || kind == .startIndexing)
            }
            return await CommandRunner.authorize(args, prompt: authorizationPrompt)
        } catch {
            return CommandResult(status: -1, output: error.localizedDescription)
        }
    }

    public func outcome(for result: CommandResult, snapshot: Snapshot) -> OperationOutcome {
        if result.status == -128 || (result.status != 0 && result.output.contains("(-128)")) {
            return .cancelled
        }
        // mdutil sometimes emits an error with exit status zero.
        let diagnostic = result.output.split(whereSeparator: \.isNewline).contains { line in
            let message = line.trimmingCharacters(in: .whitespaces).lowercased()
            return ["error", "must be root", "permission denied", "operation not permitted",
                    "unable to", "failed to", "could not resolve path", "spotlight server is disabled"].contains(where: message.hasPrefix)
        }
        guard result.status == 0, !diagnostic else { return .failed }
        if let volume {
            guard let observed = snapshot.volumes.first(where: { $0.path == volume.path && $0.uuid == volume.uuid }) else {
                return .unconfirmed
            }
            switch kind {
            case .stopIndexing: return [.disabled, .searchDisabled].contains(observed.indexing) ? .verified : .unconfirmed
            case .startIndexing: return observed.indexing == .enabled ? .verified : .unconfirmed
            case .stopSearching: return observed.indexing == .searchDisabled ? .verified : .unconfirmed
            case .eraseIndex: return observed.store == .absent ? .verified : .unconfirmed
            case .rebuildIndex: return .requested
            default: return .unconfirmed
            }
        }
        let service = snapshot.service
        switch kind {
        case .unloadService: return service.runtime == "Unloaded" ? .verified : .unconfirmed
        case .loadService: return ["Loaded", "Running"].contains(service.runtime) ? .verified : .unconfirmed
        case .disableService: return service.override == "Disabled" ? .verified : .unconfirmed
        case .enableService: return service.override == "Enabled" ? .verified : .unconfirmed
        default: return .unconfirmed
        }
    }
}

/// What happens to a checked "Keep indexing off" box once the indexing change finished.
public enum RememberFollowUp: Equatable, Sendable {
    /// Not requested, or the user cancelled authorization: nothing to save or report.
    case none
    /// The change verified, so save the rule.
    case install
    /// Requested, but the change did not verify. The rule is not saved; tell the user why.
    case skipped(String)
}

extension OperationRequest {
    // Saving the rule needs a verified "off" state: the monitor would otherwise
    // enforce a setting the user cannot see took effect. A skip must be reported.
    public func rememberFollowUp(requested: Bool, outcome: OperationOutcome) -> RememberFollowUp {
        guard requested, kind == .stopIndexing, volume != nil else { return .none }
        switch outcome {
        case .verified:
            return .install
        case .cancelled:
            return .none
        // The banner shows two lines, so keep the remedy within them at the minimum window width.
        case .failed:
            return .skipped("Not remembered: indexing could not be turned off. Turn it off again to remember this drive.")
        case .unconfirmed, .requested:
            return .skipped("Not remembered: Spotlight did not confirm indexing is off. Choose Keep off… once the disk shows Off.")
        }
    }
}

private struct RequestError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

public enum OperationOutcome: String, Codable, Sendable {
    case verified = "Verified"
    case requested = "Rebuild requested"
    case unconfirmed = "Change unconfirmed"
    case failed = "Failed"
    case cancelled = "Cancelled"
}
