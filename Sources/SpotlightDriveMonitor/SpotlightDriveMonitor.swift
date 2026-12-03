import CoreGraphics
import Darwin
import Foundation
import SpotlightCore
import SystemConfiguration

@main
struct SpotlightDriveMonitor {
    static func main() async {
        let arguments = Array(CommandLine.arguments.dropFirst())
        guard let last = arguments.last, let id = UUID(uuidString: last),
              id.uuidString.lowercased() == last.lowercased() else { exit(64) }

        if arguments.count == 1 {
            guard getuid() == 0, geteuid() == 0 else { exit(77) }
            exit(IndexingRuleProbe.run(for: id))
        }
        guard arguments.count == 2, arguments[0] == "--request-access" else { exit(64) }
        guard isConsoleUser else { exit(77) }
        exit(await requestAccess(to: id))
    }

    private static var isConsoleUser: Bool {
        let uid = getuid()
        var activeUID: uid_t = 0
        guard uid != 0, geteuid() == uid,
              SCDynamicStoreCopyConsoleUser(nil, &activeUID, nil) != nil, activeUID == uid,
              let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return session[kCGSessionOnConsoleKey as String] as? Bool == true
            && session[kCGSessionLoginDoneKey as String] as? Bool == true
            && (session[kCGSessionUserIDKey as String] as? NSNumber)?.uint32Value == uid
    }

    private static func requestAccess(to id: UUID) async -> Int32 {
        do {
            let target = try await IndexingRuleProbe.accessTarget(for: id)
            guard target.mount.hasPrefix("/Volumes/") else { return 67 }

            // Opening the selected directory for reading lets macOS apply its removable
            // volumes policy to this process. No directory entries or files are read.
            guard isConsoleUser else { return 77 }
            let fd = open(target.mount, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
            guard fd >= 0 else { return errno == EACCES || errno == EPERM ? 77 : 68 }
            defer { close(fd) }
            var filesystem = statfs()
            guard fstatfs(fd, &filesystem) == 0, (filesystem.f_flags & UInt32(MNT_LOCAL)) != 0 else { return 68 }
            let mount = withUnsafeBytes(of: &filesystem.f_mntonname) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            let source = withUnsafeBytes(of: &filesystem.f_mntfromname) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            guard mount == target.mount, source == "/dev/" + target.device else { return 68 }

            // The consent prompt can stay open while a disk is replaced or another
            // user logs in. Check the identity and session again before querying it.
            let current = try await IndexingRuleProbe.accessTarget(for: id)
            guard current == target else { return 68 }
            guard isConsoleUser else { return 77 }
            let reading = await CommandRunner.read("/usr/bin/mdutil", ["-s", "-V", target.mount])
            let lines = reading.output.components(separatedBy: .newlines).filter { !$0.isEmpty }
            let aliases = [target.mount + ":", "/System/Volumes/Data" + target.mount + ":"]
            let policies = ["Indexing enabled.", "Indexing and searching enabled.",
                            "Indexing disabled.", "Indexing and searching disabled."]
            if reading.status == 0, lines.count == 2, aliases.contains(lines[0]),
               policies.contains(lines[1].trimmingCharacters(in: .whitespaces)) { return 0 }
            if reading.output.localizedCaseInsensitiveContains("permission denied")
                || reading.output.localizedCaseInsensitiveContains("operation not permitted") { return 77 }
            return 69
        } catch let failure as IndexingRuleProbe.LookupFailure {
            return failure.code
        } catch {
            return 68
        }
    }
}
