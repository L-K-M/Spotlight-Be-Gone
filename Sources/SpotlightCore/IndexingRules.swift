import AppKit
import Foundation
import ServiceManagement

public struct RememberedDrive: Identifiable, Sendable {
    public let id: UUID
    public let name: String
    public let loaded: Bool
    public let lastExitStatus: Int32?
    public let requiresApproval: Bool
    public let usesDriveMonitor: Bool
    /// A problem with the saved rule file itself, such as an unreadable or
    /// unexpected format. The rule stays listed so the other rules remain usable.
    public let issue: String?

    init(id: UUID, name: String, loaded: Bool, lastExitStatus: Int32?, requiresApproval: Bool,
         usesDriveMonitor: Bool, issue: String? = nil) {
        self.id = id
        self.name = name
        self.loaded = loaded
        self.lastExitStatus = lastExitStatus
        self.requiresApproval = requiresApproval
        self.usesDriveMonitor = usesDriveMonitor
        self.issue = issue
    }
}

/// The system job is both the saved preference and its implementation. No second
/// preference database can get out of sync when a drive or the app is offline.
public enum IndexingRules {
    static let directory = URL(fileURLWithPath: "/Library/LaunchDaemons", isDirectory: true)
    static let prefix = "ch.lkmc.SpotlightBeGone.keep-off."

    static func label(for id: UUID) -> String { prefix + id.uuidString.lowercased() }

    // The privileged process accepts only a typed UUID, a selected mount and an
    // in-memory plist generated below. Never install code from a user-writable path.
    static let editScript = #"""
    set -eu
    export PATH=/usr/bin:/bin:/usr/sbin:/sbin LC_ALL=C
    umask 077
    fail() { echo "$1" >&2; exit 1; }
    action=$1
    uuid=$2
    dir=/Library/LaunchDaemons
    label=ch.lkmc.SpotlightBeGone.keep-off.$uuid
    file=$dir/$label.plist
    service=system/$label
    case "$uuid" in *[!a-f0-9-]*|'') fail "Invalid volume identifier." ;; esac
    [ -d "$dir" ] && [ ! -L "$dir" ] && [ "$(/usr/bin/stat -f %u "$dir")" = 0 ] || fail "Invalid system job directory."
    mode=$(/usr/bin/stat -f %Lp "$dir")
    [ "$((0$mode & 022))" -eq 0 ] || fail "The system job directory is writable by other users."

    # Serialize changes from multiple running copies. shlock also recovers a stale PID lock.
    lock="$dir/.ch.lkmc.SpotlightBeGone.keep-off.lock"
    /usr/bin/shlock -p "$$" -f "$lock" || fail "Another drive rule is being changed. Try again."
    tmp=
    old=
    cleanup() {
        result=$?
        if [ "$result" -ne 0 ] && [ "${new_helper:-no}" = yes ]; then remove_unused_helper; fi
        if [ -n "${stage:-}" ]; then /bin/rm -rf "$stage"; fi
        [ -z "$tmp" ] || /bin/rm -f "$tmp"
        [ -z "$old" ] || /bin/rm -f "$old"
        /bin/rm -f "$lock"
    }
    trap cleanup EXIT
    trap 'exit 1' HUP INT TERM

    # Accept only our own file and registration, including during repair or removal.
    [ ! -L "$file" ] || fail "Refusing a symbolic link in the job directory."
    if [ -e "$file" ]; then
        [ -f "$file" ] && [ "$(/usr/bin/stat -f '%u:%g:%Lp' "$file")" = 0:0:644 ] &&
        [ "$(/usr/bin/plutil -extract Label raw "$file")" = "$label" ] || fail "An unexpected job already uses this filename."
        first=$(/usr/bin/plutil -extract ProgramArguments.0 raw "$file")
        case "$first" in
            /Library/PrivilegedHelperTools/ch.lkmc.SpotlightBeGone.DriveMonitor.app/Contents/MacOS/SpotlightDriveMonitor)
                [ "$(/usr/bin/plutil -extract ProgramArguments.1 raw "$file")" = "$uuid" ] || fail "Unexpected monitor UUID." ;;
            /bin/sh)
                [ "$(/usr/bin/plutil -extract ProgramArguments.3 raw "$file")" = SpotlightBeGone ] &&
                [ "$(/usr/bin/plutil -extract ProgramArguments.4 raw "$file")" = "$uuid" ] || fail "Unexpected legacy job." ;;
            *) fail "An unexpected job already uses this filename." ;;
        esac
    fi
    registered() {
        if info=$(/bin/launchctl print "$service" 2>&1); then
            printf '%s\n' "$info" | /usr/bin/grep -Fxq "$(printf '\tpath = %s' "$file")" || fail "Another job uses this service label."
            return 0
        else
            code=$?
            [ "$code" -eq 113 ] || fail "$info"
            return 1
        fi
    }
    unload() {
        /bin/launchctl bootout "$service" || fail "macOS could not unload the saved rule."
        for attempt in 1 2 3 4 5; do
            if ! registered; then return; fi
            /bin/sleep 1
        done
        fail "macOS is still unloading this rule. Try again."
    }
    loaded=no
    if registered; then loaded=yes; fi
    if [ "$action" = remove ]; then
        if [ "$loaded" = yes ]; then unload; fi
        /bin/rm -f "$file"
        remove_unused_helper
        exit 0
    fi
    [ "$action" = install ] || fail "Unknown rule operation."
    mount=$3
    info=$(/usr/sbin/diskutil info -plist "$mount") || fail "Could not identify the selected disk."
    observed=$(printf '%s' "$info" | /usr/bin/plutil -extract VolumeUUID raw - | /usr/bin/tr '[:upper:]' '[:lower:]')
    point=$(printf '%s' "$info" | /usr/bin/plutil -extract MountPoint raw -)
    [ "$observed" = "$uuid" ] && [ "$point" = "$mount" ] || fail "The selected disk changed. Refresh and try again."

    prepare_helper "$5" "$6" "$7"
    tmp=$(/usr/bin/mktemp "$dir/.$label.XXXXXXXX")
    printf '%s' "$4" | /usr/bin/base64 -D > "$tmp"
    /usr/bin/plutil -lint "$tmp" > /dev/null
    /usr/sbin/chown root:wheel "$tmp"
    /bin/chmod 0644 "$tmp"
    if [ "$loaded" = yes ] && /usr/bin/cmp -s "$file" "$tmp"; then
        /bin/launchctl kickstart "$service"
        exit 0
    fi
    if [ -f "$file" ]; then
        old=$(/usr/bin/mktemp "$dir/.$label.old.XXXXXXXX")
        /bin/cp -p "$file" "$old"
    fi
    if [ "$loaded" = yes ]; then unload; fi
    /bin/mv -f "$tmp" "$file"
    tmp=
    if /bin/launchctl bootstrap system "$file"; then exit 0; fi
    if [ -n "$old" ]; then /bin/mv -f "$old" "$file"; old=; else /bin/rm -f "$file"; fi
    if [ "$loaded" = yes ]; then /bin/launchctl bootstrap system "$file" || fail "macOS could not restore the previous rule. Open Remembered drives."; fi
    fail "macOS could not register this background rule. Review Login Items in System Settings."
    """#

    public static func canRemember(_ volume: Volume) -> Bool {
        (try? ruleID(for: volume)) != nil
    }

    // Keep in step with `identifyMount` in IndexingRuleProbe.swift. The monitor finds a
    // saved disk only as the startup disk or a direct child of /Volumes whose name has
    // no control characters, so a rule for any other mount could never be applied.
    private static func ruleID(for volume: Volume) throws -> UUID {
        guard let id = volume.uuid.flatMap(UUID.init(uuidString:)) else {
            throw RuleError("A valid volume identifier is required.")
        }
        if volume.path == "/" { return id }

        let prefix = "/Volumes/"
        let name = volume.path.dropFirst(prefix.count)
        guard volume.path.hasPrefix(prefix), !name.isEmpty, name != ".", name != "..", !name.contains("/"),
              !name.contains(where: \.isNewline),
              !name.utf8.contains(where: { $0 < 32 || $0 == 127 }) else {
            throw RuleError("Choose the startup disk or a disk mounted directly in /Volumes whose name has no line breaks or control characters.")
        }
        return id
    }

    static func installArguments(for volume: Volume) throws -> [String] {
        let id = try ruleID(for: volume)
        let path = spotlightMount(for: volume.path)
        let plist: [String: Any] = [
            "Label": label(for: id), "Comment": volume.name,
            "AssociatedBundleIdentifiers": ["ch.lkmc.SpotlightBeGone"],
            "ProgramArguments": [DriveMonitorInstallation.executable, id.uuidString.lowercased()],
            "RunAtLoad": true, "StartOnMount": true, "StartInterval": 60,
            "ProcessType": "Background", "LowPriorityIO": true
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
        return ["/bin/sh", "-c", editScript, "SpotlightBeGone", "install", id.uuidString.lowercased(), path, data.base64EncodedString()]
    }

    static func removeArguments(for id: UUID) -> [String] {
        ["/bin/sh", "-c", editScript, "SpotlightBeGone", "remove", id.uuidString.lowercased()]
    }

    public static func remember(_ volume: Volume) async throws {
        try await execute(installArguments(for: volume) + DriveMonitorInstallation.runningApplication(), prompt: "Install the background rule that keeps indexing off on the selected drive.")
    }

    public static func forget(_ id: UUID) async throws {
        try await execute(removeArguments(for: id), prompt: "Remove the background indexing rule for the selected drive.")
    }

    private static func execute(_ args: [String], prompt: String) async throws {
        var command = args
        command[2] = DriveMonitorInstallation.functions + "\n" + editScript
        let result = await CommandRunner.authorize(command, prompt: prompt)
        guard result.status == 0 else {
            if result.output.contains("(-128)") { throw CancellationError() }
            throw RuleError(result.output.isEmpty ? "macOS could not update the background rule." : result.output)
        }
    }

    // One unreadable file must not hide the other rules: each file is reported on
    // its own, with the problem attached, and the registration checks run together.
    public static func read() async throws -> [RememberedDrive] {
        try await read(from: directory)
    }

    static func read(from directory: URL) async throws -> [RememberedDrive] {
        let entries = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let files = entries.filter { file in
            let name = file.deletingPathExtension().lastPathComponent
            guard file.pathExtension == "plist", name.hasPrefix(prefix),
                  let id = UUID(uuidString: String(name.dropFirst(prefix.count))) else { return false }
            return label(for: id) == name
        }
        return await withTaskGroup(of: RememberedDrive?.self) { group in
            for file in files { group.addTask { await readRule(file) } }
            var rules: [RememberedDrive] = []
            for await rule in group { if let rule { rules.append(rule) } }
            return rules.sorted {
                let comparison = $0.name.localizedStandardCompare($1.name)
                return comparison == .orderedSame ? $0.id.uuidString < $1.id.uuidString : comparison == .orderedAscending
            }
        }
    }

    private static func readRule(_ file: URL) async -> RememberedDrive? {
        let name = file.deletingPathExtension().lastPathComponent
        let id = UUID(uuidString: String(name.dropFirst(prefix.count)))!
        let registration = await CommandRunner.read("/bin/launchctl", ["print", "system/" + name])
        let state = jobStatus(registration)
        let approval = SMAppService.statusForLegacyPlist(at: file) == .requiresApproval
        let unreadable = "The saved rule for \(id.uuidString) is unreadable. Forget it and choose Keep indexing off again."
        let plist: [String: Any]
        do {
            let data = try Data(contentsOf: file)
            guard let decoded = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
                return RememberedDrive(id: id, name: "Unreadable rule", loaded: state.loaded, lastExitStatus: state.lastExitStatus,
                                       requiresApproval: approval, usesDriveMonitor: false, issue: unreadable)
            }
            plist = decoded
        } catch CocoaError.fileReadNoSuchFile {
            // Removed by another copy of the app between listing and reading.
            return nil
        } catch {
            return RememberedDrive(id: id, name: "Unreadable rule", loaded: state.loaded, lastExitStatus: state.lastExitStatus,
                                   requiresApproval: approval, usesDriveMonitor: false, issue: unreadable)
        }
        let savedName = plist["Comment"] as? String ?? id.uuidString
        guard plist["Label"] as? String == name, let args = plist["ProgramArguments"] as? [String] else {
            return RememberedDrive(id: id, name: savedName, loaded: state.loaded, lastExitStatus: state.lastExitStatus,
                                   requiresApproval: approval, usesDriveMonitor: false,
                                   issue: "The saved rule for \(id.uuidString) has an unexpected format.")
        }
        let monitor = args == [DriveMonitorInstallation.executable, id.uuidString.lowercased()]
        let legacy = args.count == 5 && args[0] == "/bin/sh" && args[3] == "SpotlightBeGone" && args[4] == id.uuidString.lowercased()
        guard monitor || legacy else {
            return RememberedDrive(id: id, name: savedName, loaded: state.loaded, lastExitStatus: state.lastExitStatus,
                                   requiresApproval: approval, usesDriveMonitor: false,
                                   issue: "The saved rule for \(id.uuidString) runs an unexpected program.")
        }
        return RememberedDrive(id: id, name: savedName, loaded: state.loaded, lastExitStatus: state.lastExitStatus,
                               requiresApproval: approval, usesDriveMonitor: monitor)
    }

    public static var driveMonitorURL: URL { DriveMonitorInstallation.bundle }

    @MainActor
    public static func requestDriveAccess(_ id: UUID) async throws {
        let config = NSWorkspace.OpenConfiguration()
        config.arguments = ["--request-access", id.uuidString.lowercased()]
        config.createsNewApplicationInstance = true
        config.addsToRecentItems = false
        _ = try await withCheckedThrowingContinuation { (completion: CheckedContinuation<NSRunningApplication, Error>) in
            NSWorkspace.shared.openApplication(at: DriveMonitorInstallation.bundle, configuration: config) { app, error in
                if let app { completion.resume(returning: app) }
                else { completion.resume(throwing: error ?? RuleError("Could not open Spotlight Drive Monitor.")) }
            }
        }
    }

    static func jobStatus(_ result: CommandResult) -> (loaded: Bool, lastExitStatus: Int32?) {
        guard result.status == 0 else { return (false, nil) }
        for field in result.output.components(separatedBy: .newlines) where field.hasPrefix("\t") && !field.hasPrefix("\t\t") {
            if field.hasPrefix("\tlast exit code = ") {
                let value = field.dropFirst("\tlast exit code = ".count).split(separator: ":").first
                if let number = value.flatMap({ Int32($0) }) { return (true, number) }
            }
            if field.hasPrefix("\tlast terminating signal = ") { return (true, -1) }
        }
        return (true, nil)
    }

    private struct RuleError: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
