import Foundation

public enum IndexSizeReading: Codable, Equatable, Sendable {
    case measured(bytes: Int64, at: Date)
    case empty
    case absent
    case needsAccess
    case privacyRestricted
    case unavailable(String)

    public var bytes: Int64? {
        switch self {
        case .measured(let bytes, _): return bytes
        case .absent, .empty: return 0
        default: return nil
        }
    }

    public var displayText: String {
        switch self {
        case .measured(let bytes, _):
            return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        case .empty, .absent: return "0 bytes"
        case .needsAccess, .privacyRestricted: return "Access required"
        case .unavailable: return "Unavailable"
        }
    }

    public var detail: String {
        switch self {
        case .measured(let bytes, let date):
            return "\(bytes.formatted()) bytes allocated · Measured \(date.formatted(date: .abbreviated, time: .standard))"
        case .empty: return "The index directory exists and has no allocated blocks."
        case .absent: return "The index directory is absent."
        case .needsAccess: return "macOS denied access to part of the index."
        case .privacyRestricted: return "macOS privacy settings restrict this index. Review Spotlight Be Gone in Full Disk Access, then refresh the size."
        case .unavailable(let reason): return reason
        }
    }

    private enum CodingKeys: String, CodingKey { case state, bytes, date, reason }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .state) {
        case "measured":
            self = .measured(bytes: try container.decode(Int64.self, forKey: .bytes), at: try container.decode(Date.self, forKey: .date))
        case "empty": self = .empty
        case "absent": self = .absent
        case "needsAccess": self = .needsAccess
        case "privacyRestricted": self = .privacyRestricted
        case "unavailable": self = .unavailable(try container.decode(String.self, forKey: .reason))
        case let state:
            throw DecodingError.dataCorruptedError(forKey: .state, in: container, debugDescription: "Unknown index size state \(state).")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .measured(let bytes, let date):
            try container.encode("measured", forKey: .state)
            try container.encode(bytes, forKey: .bytes)
            try container.encode(date, forKey: .date)
        case .empty: try container.encode("empty", forKey: .state)
        case .absent: try container.encode("absent", forKey: .state)
        case .needsAccess: try container.encode("needsAccess", forKey: .state)
        case .privacyRestricted: try container.encode("privacyRestricted", forKey: .state)
        case .unavailable(let reason):
            try container.encode("unavailable", forKey: .state)
            try container.encode(reason, forKey: .reason)
        }
    }
}

public enum IndexSizeProbe {
    public static func measure(_ volume: Volume, authorized: Bool = false) async -> IndexSizeReading {
        let result: CommandResult
        do {
            let args = try guardedArguments(for: volume)
            if authorized {
                result = await CommandRunner.authorizeIndexSize(volume)
            } else {
                result = await CommandRunner.read(args[0], Array(args.dropFirst()), timeout: 45)
            }
        } catch {
            return .unavailable(error.localizedDescription)
        }
        let size = reading(from: result)
        if authorized, size == .needsAccess {
            return .privacyRestricted
        }
        return size
    }

    // Every path component must be a directory on the selected filesystem. Entering
    // it pins the next lookup to that directory; rechecking the inode catches swaps.
    static let inspectCandidate = #"""
    inspect_candidate() (
        candidate=$1
        mode=$2
        lookup_root=$scan_root
        IFS=/; set -f; set -- $candidate; unset IFS
        while [ "$#" -gt 0 ]; do
            part=$1; shift
            item=${lookup_root%/}/$part
            if record=$(/usr/bin/stat -f '%HT:%d:%i' "$item" 2>&1); then
                case "$record" in "Directory:$scan_device:"*) ;; *) echo "Unsafe index path on the selected disk." >&2; exit 1 ;; esac
            elif [ "$mode" = metadata ] && [ "$record" = "stat: $item: stat: No such file or directory" ]; then
                echo absent; exit 0
            else
                printf '%s\n' "$record" >&2; exit 1
            fi
            if [ "$#" -gt 0 ] || [ "$mode" = measure ]; then
                cd -P "$item" || exit 1
                [ "$(/usr/bin/stat -f '%HT:%d:%i' .)" = "$record" ] || { echo "The index directory changed." >&2; exit 1; }
                lookup_root=.
            fi
        done
        if [ "$mode" = measure ]; then
            [ "$record" = "$expected_entry" ] || { echo "The index directory changed." >&2; exit 1; }
            BLOCKSIZE=512 /usr/bin/du -sxP .
        else
            printf '%s\n' "$record"
        fi
    )
    """#

    static func scanScript(for volumePath: String) -> String {
        // This literal is built exclusively from our fixed, space-free relative paths.
        let candidates = spotlightIndexRelativePaths(for: volumePath).joined(separator: " ")
        return inspectCandidate + "\nindex_candidates='\(candidates)'\n" + #"""
        index_entry() {
            for candidate in $index_candidates; do
                entry=$(inspect_candidate "$candidate" metadata) || return 1
                if [ "$entry" != absent ]; then
                    printf '%s|%s\n' "$candidate" "$entry"
                    return 0
                fi
            done
            echo absent
        }
        volume_node=$(/usr/bin/stat -f '%d:%i' .)
        scan_device=${volume_node%:*}
        scan_root=.
        entry_before=$(index_entry) || exit 1
        if [ "$entry_before" = absent ]; then
            measurement=absent
        else
            expected_entry=${entry_before#*|}
            measurement=$(inspect_candidate "${entry_before%|*}" measure) || exit 1
        fi
        """#
    }

    static func guardedArguments(for volume: Volume) throws -> [String] {
        let path = spotlightMount(for: volume.path)
        guard let uuid = volume.uuid.flatMap(UUID.init(uuidString:)),
              path.hasPrefix("/"), !path.utf8.contains(0), !path.contains(where: \.isNewline) else {
            throw MeasurementError.invalidVolume
        }
        let script = "verify_mount() {\n" + OperationRequest.mountGuard + "\n}\n" + #"""
        verify_mount "$@"
        """# + "\n" + scanScript(for: volume.path) + "\n" + #"""
        verify_mount "$@"
        [ "$(/usr/bin/stat -f '%d:%i' .)" = "$volume_node" ] && [ "$(index_entry)" = "$entry_before" ] || fail "The disk or its index changed during measurement."
        printf '%s\n' "$measurement"
        """#
        return ["/bin/sh", "-c", script, "SpotlightBeGone", path, uuid.uuidString]
    }

    static func reading(from result: CommandResult, date: Date = Date()) -> IndexSizeReading {
        let message = result.output.lowercased()
        if message.contains("operation not permitted") { return .privacyRestricted }
        if message.contains("permission denied") || message.contains("not authorized") {
            return .needsAccess
        }
        guard result.status == 0 else {
            if message.contains("timed out") { return .unavailable("The size check timed out. Refresh to try again.") }
            if result.status == -128 || message.contains("(-128)") { return .unavailable("Authorization was cancelled.") }
            if message.contains("changed") { return .unavailable("The disk or its index changed during measurement.") }
            return .unavailable("The size check could not finish on the selected disk.")
        }
        if result.output == "absent" { return .absent }
        // du reports allocated 512-byte blocks. Require a single complete successful
        // summary. In particular, never publish the partial totals du prints on errors.
        let fields = result.output.components(separatedBy: "\t")
        guard fields.count == 2, fields[1] == ".", !fields[0].isEmpty,
              fields[0].utf8.allSatisfy({ (48...57).contains($0) }),
              let blocks = Int64(fields[0]), blocks <= Int64.max / 512 else {
            return .unavailable("The disk did not return a complete size measurement.")
        }
        return blocks > 0 ? .measured(bytes: blocks * 512, at: date) : .empty
    }

    private enum MeasurementError: LocalizedError {
        case invalidVolume
        var errorDescription: String? { "A verified mount path and volume identifier are required to measure the index." }
    }
}
