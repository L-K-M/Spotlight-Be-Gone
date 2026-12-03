import Darwin
import Foundation

// sudo starts its askpass helper as the login user and reads only its stdout pipe.
// Accept requests from the copy of sudo launched directly by our own app bundle.
func trustedSudoRequest() -> Bool {
    guard getuid() != 0, getuid() == geteuid(),
          let expected = ProcessInfo.processInfo.environment["SB_APP_PID"].flatMap(Int32.init),
          let ownPath = executablePath(getpid()),
          executablePath(getppid()) == "/usr/bin/sudo" else { return false }

    var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getppid()]
    var parent = kinfo_proc()
    var length = MemoryLayout<kinfo_proc>.size
    guard sysctl(&query, 4, &parent, &length, nil, 0) == 0,
          length == MemoryLayout<kinfo_proc>.size,
          parent.kp_eproc.e_ppid == expected,
          let requester = executablePath(expected) else { return false }
    var output = stat()
    guard fstat(STDOUT_FILENO, &output) == 0, (output.st_mode & S_IFMT) == S_IFIFO else { return false }

    let helper = URL(fileURLWithPath: ownPath)
    let directory = helper.deletingLastPathComponent()
    guard directory.lastPathComponent == "Helpers",
          directory.deletingLastPathComponent().lastPathComponent == "Contents" else { return false }
    let main = directory.deletingLastPathComponent().appendingPathComponent("MacOS/SpotlightBeGone")
    return URL(fileURLWithPath: requester).resolvingSymlinksInPath() == main.resolvingSymlinksInPath()
}

private func executablePath(_ pid: pid_t) -> String? {
    var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
    guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
    return String(decoding: buffer.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self)
}
