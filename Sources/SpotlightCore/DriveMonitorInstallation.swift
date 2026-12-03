import AppKit
import Foundation
import Security

enum DriveMonitorInstallation {
    static let bundle = URL(fileURLWithPath: "/Library/PrivilegedHelperTools/ch.lkmc.SpotlightBeGone.DriveMonitor.app")
    static let executable = bundle.appendingPathComponent("Contents/MacOS/SpotlightDriveMonitor").path

    // Bind the staged app to this running executable's signature, including the
    // nested monitor's signed resource seal. The root process verifies its own
    // private copy before installing any executable from the app's writable bundle.
    static func runningApplication() throws -> [String] {
        var code: SecCode?
        var staticCode: SecStaticCode?
        var info: CFDictionary?
        guard Bundle.main.bundleIdentifier == "ch.lkmc.SpotlightBeGone",
              SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
              SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let hash = (info as? [String: Any])?[kSecCodeInfoUnique as String] as? Data, hash.count == 20 else {
            throw ErrorMessage("Open the packaged Spotlight Be Gone app to install a background rule.")
        }
        let cdhash = hash.map { String(format: "%02x", $0) }.joined()
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString("cdhash H\"\(cdhash)\"" as CFString, [], &requirement) == errSecSuccess,
              SecCodeCheckValidity(code, [], requirement) == errSecSuccess else {
            throw ErrorMessage("The app changed since it opened. Reopen Spotlight Be Gone and try again.")
        }
        #if arch(arm64)
        let arch = "arm64"
        #else
        let arch = "x86_64"
        #endif
        return [Bundle.main.bundlePath, cdhash, arch]
    }

    // Source files are never executed in place. Stage only expected regular files
    // in a root-private directory, and validate the running architecture plus
    // all nested signatures. Install one shared helper for all remembered drives.
    static let functions = #"""
    helper_dir=/Library/PrivilegedHelperTools
    helper=$helper_dir/ch.lkmc.SpotlightBeGone.DriveMonitor.app
    monitor_id=ch.lkmc.SpotlightBeGone.DriveMonitor
    stage=
    new_helper=no
    valid_helper() {
        [ ! -L "$helper" ] && [ -d "$helper" ] &&
        [ "$(/usr/bin/stat -f '%u:%g:%Lp' "$helper")" = 0:0:755 ] &&
        /usr/bin/codesign --verify --strict -R="identifier \"$monitor_id\"" "$helper"
    }
    remove_unused_helper() {
        for rule in "$dir"/ch.lkmc.SpotlightBeGone.keep-off.*.plist; do [ ! -e "$rule" ] || return 0; done
        if [ -e "$helper" ]; then
            valid_helper || fail "Could not verify the installed monitor before removal."
            /bin/rm -r "$helper"
        fi
    }
    prepare_helper() {
        source=$1
        hash=$2
        architecture=$3
        case "$architecture" in arm64|x86_64) ;; *) fail "Unknown app architecture." ;; esac
        printf '%s\n' "$hash" | /usr/bin/grep -Eq '^[a-f0-9]{40}$' || fail "Invalid app signature."
        [ ! -L "$helper_dir" ] && [ -d "$helper_dir" ] && [ "$(/usr/bin/stat -f %u "$helper_dir")" = 0 ] || fail "Invalid helper directory."
        permissions=$(/usr/bin/stat -f %Lp "$helper_dir")
        [ "$((0$permissions & 022))" -eq 0 ] || fail "The helper directory must be protected."
        stage=$(/usr/bin/mktemp -d "$helper_dir/.ch.lkmc.SpotlightBeGone.XXXXXXXX")
        host="$stage/Spotlight Be Gone.app"
        nested="Contents/Helpers/Spotlight Drive Monitor.app"
        for part in "" "$nested/"; do
            for entry in Contents/Info.plist Contents/Resources/AppIcon.icns Contents/_CodeSignature/CodeResources; do
                copy_sealed_file "$part$entry" 644
            done
        done
        copy_sealed_file Contents/MacOS/SpotlightBeGone 755
        copy_sealed_file Contents/Helpers/SpotlightAuthorization 755
        copy_sealed_file "$nested/Contents/MacOS/SpotlightDriveMonitor" 755
        /usr/bin/codesign --verify --strict --deep "$host" || fail "The staged app does not match its resource signature."
        /usr/bin/codesign --verify --strict -a "$architecture" -R="cdhash H\"$hash\"" "$host" || fail "The packaged app changed since it was opened."
        /usr/bin/codesign --verify --strict -R="identifier \"$monitor_id\"" "$host/$nested" || fail "Invalid drive monitor signature."
        if [ -L "$helper" ]; then fail "The installed monitor is a symbolic link."; fi
        if [ -e "$helper" ]; then
            valid_helper || fail "An unexpected app occupies the helper location."
            if /usr/bin/diff -qr "$host/$nested" "$helper" >/dev/null; then return 0; fi
            /bin/mv "$helper" "$stage/previous.app"
        else
            new_helper=yes
        fi
        /bin/chmod 0755 "$host/$nested" "$host/$nested/Contents" "$host/$nested/Contents/MacOS" "$host/$nested/Contents/Resources" "$host/$nested/Contents/_CodeSignature"
        if ! /bin/mv "$host/$nested" "$helper"; then
            if [ -d "$stage/previous.app" ]; then /bin/mv "$stage/previous.app" "$helper"; fi
            fail "Could not install the drive monitor."
        fi
    }
    copy_sealed_file() {
        relative=$1
        [ -f "$source/$relative" ] && [ ! -L "$source/$relative" ] || fail "The app is missing a sealed file."
        /bin/mkdir -p "$host/${relative%/*}"
        /usr/bin/install -m "$2" "$source/$relative" "$host/$relative"
    }
    """#

    struct ErrorMessage: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}
