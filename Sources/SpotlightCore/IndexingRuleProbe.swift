import Foundation

// The monitor passes the saved UUID after the fixed shell program. Disk names and mount
// paths are data from diskutil; the job never stores a pathname as its identity.
public enum IndexingRuleProbe {
    // Keep the signed monitor process alive as the parent of the fixed rule.
    public static func run(for id: UUID) -> Int32 {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sh")
        child.arguments = ["-c", script, "SpotlightBeGone", id.uuidString]
        child.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL": "C", "LANG": "C"]
        child.currentDirectoryURL = URL(fileURLWithPath: "/", isDirectory: true)
        child.standardInput = FileHandle.nullDevice
        do {
            try child.run()
            child.waitUntilExit()
            return child.terminationReason == .exit ? child.terminationStatus : 128 + child.terminationStatus
        } catch {
            return 71
        }
    }

    package struct LookupFailure: Error {
        package let code: Int32
    }

    // Resolve exactly the same mounted UUID as the rule, without entering its
    // mount point, reading its contents, or running an indexing command.
    package static func accessTarget(for id: UUID) async throws -> (mount: String, device: String) {
        let command = identifyMount + "\n" + #"printf '%s\n%s\nend\n' "$mount" "$device""#
        let result = await CommandRunner.read("/bin/sh", ["-c", command, "SpotlightBeGone", id.uuidString])
        guard result.status == 0 else { throw LookupFailure(code: result.status > 0 ? result.status : 65) }
        let fields = result.output.components(separatedBy: "\n")
        guard fields.count == 3, fields[2] == "end" else { throw LookupFailure(code: 68) }
        return (fields[0], fields[1])
    }

    private static let identifyMount = #"""
    set -eu
    export LC_ALL=C PATH=/usr/bin:/bin:/usr/sbin:/sbin
    fail() { printf '%s\n' "$2" >&2; exit "$1"; }

    [ "$#" = 1 ] || fail 64 'Expected one volume UUID.'
    case "$1" in ''|*[!0123456789ABCDEFabcdef-]*) fail 64 'Invalid volume UUID.' ;; esac
    printf '%s\n' "$1" | /usr/bin/grep -Eq '^[[:xdigit:]]{8}(-[[:xdigit:]]{4}){3}-[[:xdigit:]]{12}$' || fail 64 'Invalid volume UUID.'
    expected=$(printf '%s' "$1" | /usr/bin/tr '[:lower:]' '[:upper:]')

    # A UUID lookup by itself can silently choose the first of two mounted clones.
    # Parse Apple's structured inventory, including hidden mounted volumes in the count.
    locate() {
        inventory=$(/usr/sbin/diskutil list -plist) || fail 65 'Cannot read the disk inventory.'
        disks="/plist/dict/key[.='AllDisksAndPartitions']/following-sibling::*[1][self::array]"
        matches="$disks//dict[key[.='VolumeUUID']/following-sibling::*[1][translate(.,'abcdef','ABCDEF')='$expected'] and key[.='MountPoint']/following-sibling::*[1][self::string and string-length(.)>0]]"
        query="concat(count($disks),':',count($matches),':',string(($matches)[1]/key[.='DeviceIdentifier']/following-sibling::*[1]))"
        found=$(printf '%s' "$inventory" | /usr/bin/xmllint --nonet --xpath "$query" -) || fail 65 'Cannot parse the disk inventory.'
        case "$found" in
            1:0:) printf '%s\n' absent ;;
            1:1:*) identifier=${found#1:1:}
                case "$identifier" in ''|*[!disk0123456789]*) fail 65 'Invalid device identifier in disk inventory.' ;; esac
                printf '%s\n' "$identifier" | /usr/bin/grep -Eq '^disk[0-9]+(s[0-9]+)*$' || fail 65 'Invalid device identifier in disk inventory.'
                printf '%s\n' "$identifier" ;;
            1:*) fail 66 'Multiple mounted copies share this volume UUID.' ;;
            *) fail 65 'Unrecognized disk inventory.' ;;
        esac
    }

    device=$(locate) || exit $?
    [ "$device" != absent ] || exit 0
    field() { printf '%s' "$info" | /usr/bin/plutil -extract "$1" raw -n -; }
    validate_info() {
        [ "$(field DeviceIdentifier)" = "$device" ] && [ "$(field DeviceNode)" = "/dev/$device" ] &&
        [ "$(field VolumeUUID | /usr/bin/tr '[:lower:]' '[:upper:]')" = "$expected" ] || fail 68 'Selected device identity changed.'
        [ "$(field WritableVolume)" = true ] || fail 67 'Selected volume is not writable.'
    }
    info=$(/usr/sbin/diskutil info -plist "$device") || fail 68 'Cannot inspect selected device.'
    validate_info
    # Append a marker to preserve trailing newlines through command substitution.
    raw=$(field MountPoint && printf .) || fail 68 'Cannot read the mount point.'
    mount=${raw%.}
    case "$mount" in
        *'
    '*|/Volumes/|/Volumes/.|/Volumes/..|/Volumes/*/*) fail 67 'Unsupported mount point.' ;;
        /System/Volumes/Data|/Volumes/*) ;;
        *) fail 67 'Unsupported mount point.' ;;
    esac
    printf '%s' "$mount" | /usr/bin/grep -q '[[:cntrl:]]' && fail 67 'Unsupported mount name.'
    """#

    static let script = identifyMount + "\n" + #"""
    indexing() {
        read_error=0
        report=$(/usr/bin/mdutil -s -V "$1" 2>&1) || read_error=$?
        case "$report" in *"Permission denied"|*"Operation not permitted"|*"Permission denied."|*"Operation not permitted.") return 77 ;; esac
        [ "$read_error" = 0 ] || return 69
        printf '%s\n' "$report" | SB_EXPECTED_MOUNT="$mount" /usr/bin/awk '
            NR == 1 {
                p = ENVIRON["SB_EXPECTED_MOUNT"]; alias = "/System/Volumes/Data" p
                if ($0 != p ":" && !(index(p, "/Volumes/") == 1 && $0 == alias ":")) exit 1
                next
            }
            NF { sub(/^[[:space:]]+/, ""); sub(/[[:space:]]+$/, ""); value = $0; count++ }
            END {
                if (count != 1) exit 1
                if (value == "Indexing enabled." || value == "Indexing and searching enabled.") print "on"
                else if (value == "Indexing disabled." || value == "Indexing and searching disabled.") print "off"
                else exit 1
            }' || return 69
    }
    # The volume API asks Spotlight about a mount without entering the directory.
    # An already-off drive needs no filesystem access or privileged intervention.
    state=$(indexing "$mount") || fail "$?" 'Cannot read an unambiguous Spotlight policy for the selected mount.'
    [ "$state" = on ] || exit 0
    [ ! -L "$mount" ] || fail 67 'Selected mount is a symlink.'
    cd -P "$mount" || fail 77 'Cannot access the selected mount to pin it.'
    [ "$PWD" = "$mount" ] || fail 68 'Selected mount path changed.'
    node=$(/usr/bin/stat -f '%d:%i' .) || fail 77 'Cannot read the pinned mount point.'
    check_pin() {
        info=$(/usr/sbin/diskutil info -plist .) || fail 68 'Selected volume was disconnected.'
        validate_info
        [ "$(field MountPoint && printf .)" = "$raw" ] &&
        [ "$(/usr/bin/stat -f '%d:%i' "$mount")" = "$node" ] &&
        [ "$(/usr/bin/stat -f '%d:%i' .)" = "$node" ] || fail 68 'Selected mount point was replaced.'
    }
    current=$(locate) || exit $?
    [ "$current" = "$device" ] || fail 68 'Mounted copies of the selected volume changed.'
    check_pin
    # Read the current policy again after discovery, before issuing the sole mutation.
    state=$(indexing .) || fail "$?" 'Spotlight state changed or became unreadable.'
    [ "$state" = on ] || exit 0
    result=$(/usr/bin/mdutil -i off -V . 2>&1) || fail 74 'macOS declined to turn off indexing.'
    if printf '%s\n' "$result" | /usr/bin/grep -Eiq '(error:|permission denied|operation not permitted|must be root|could not resolve path)'; then
        fail 74 'macOS reported an error while turning off indexing.'
    fi
    for delay in 0 1 2; do
        if [ "$delay" != 0 ]; then /bin/sleep "$delay"; fi
        check_pin
        if verified=$(indexing .); then
            [ "$verified" != off ] || exit 0
        else
            code=$?
            [ "$code" != 77 ] || fail 77 'Permission denied while verifying the selected volume.'
        fi
    done
    fail 73 'Could not verify that Spotlight indexing is off.'
    """#
}
