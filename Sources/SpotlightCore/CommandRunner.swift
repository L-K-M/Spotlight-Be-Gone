import Darwin
import Foundation

public struct CommandResult: Codable, Sendable {
    public let status: Int32
    public let output: String

    var requiresRoot: Bool {
        output.split(whereSeparator: \.isNewline).contains { line in
            let diagnostic = line.trimmingCharacters(in: .whitespaces).lowercased()
            return diagnostic.hasPrefix("must be root") ||
                (diagnostic.hasPrefix("error:") && diagnostic.contains("try as root"))
        }
    }

    public init(status: Int32, output: String) {
        self.status = status
        self.output = output
    }
}

public enum CommandRunner {
    public static func read(_ executable: String, _ arguments: [String]) async -> CommandResult {
        await read(executable, arguments, timeout: 10)
    }

    static func read(_ executable: String, _ arguments: [String], timeout: TimeInterval) async -> CommandResult {
        await execute(executable, arguments, timeout: timeout)
    }

    // Mutations are allowed to finish even when macOS takes time to authorize or erase a store.
    static func authorize(_ arguments: [String], prompt: String = "Spotlight Be Gone wants to change a system setting.") async -> CommandResult {
        let script = """
        on run argv
            set reason to item 1 of argv
            set commandParts to {}
            repeat with arg in rest of argv
                set end of commandParts to quoted form of (contents of arg)
            end repeat
            set AppleScript's text item delimiters to " "
            set commandLine to commandParts as text
            with timeout of 86400 seconds
                return do shell script commandLine with administrator privileges with prompt reason
            end timeout
        end run
        """
        return await execute("/usr/bin/osascript", ["-e", script, "--", prompt] + arguments, timeout: nil)
    }

    static func authorizeIndexSize(_ volume: Volume) async -> CommandResult {
        do {
            let arguments = try IndexSizeProbe.guardedArguments(for: volume)
            return await authorizeDisk(volume, arguments: arguments, action: "Measure index size")
        } catch {
            return CommandResult(status: -1, output: error.localizedDescription)
        }
    }

    // Launch sudo as a direct child of the app, in the logged-in user's session.
    // Only our fixed operation/measurement plans reach here. sudo communicates with
    // its askpass process through a private pipe, separate from our command output.
    static func authorizeDisk(_ volume: Volume, arguments: [String], action: String,
                              tryAsOwner: Bool = false) async -> CommandResult {
        let bundle = Bundle.main.bundleURL
        let helper = bundle.appendingPathComponent("Contents/Helpers/SpotlightAuthorization")
        guard bundle.pathExtension == "app", FileManager.default.isExecutableFile(atPath: helper.path) else {
            return CommandResult(status: -1, output: "Open the packaged Spotlight Be Gone app to authorize disk operations.")
        }
        do {
            let selected = volume.path == "/" ? nil : try await VolumeAccess.choose(volume)
            let scoped = selected?.startAccessingSecurityScopedResource() == true
            defer { if scoped { selected?.stopAccessingSecurityScopedResource() } }
            // mdutil permits the owner of some volumes to toggle indexing directly.
            // Retry only this idempotent operation and only on an explicit root requirement.
            if tryAsOwner, let executable = arguments.first {
                let result = await execute(executable, Array(arguments.dropFirst()), timeout: nil)
                if !result.requiresRoot { return result }
            }
            let env = ["SUDO_ASKPASS": helper.path, "SB_APP_PID": String(getpid()),
                       "SB_AUTH_REASON": "\(action) on \(volume.name)"]
            let result = await execute("/usr/bin/sudo", ["-A", "--"] + arguments, timeout: nil, extraEnvironment: env)
            return sudoAuthentication(result)
        } catch is CancellationError {
            return CommandResult(status: -128, output: "Disk selection was cancelled.")
        } catch {
            return CommandResult(status: -1, output: error.localizedDescription)
        }
    }

    static let helperRefusal = "Spotlight Be Gone password helper:"

    /// sudo reports a password helper that refused or failed exactly like a user who
    /// typed nothing. The helper marks a refusal on stderr so the two are told apart:
    /// one is a failure the user should act on, the other a cancellation.
    static func sudoAuthentication(_ result: CommandResult) -> CommandResult {
        guard result.status != 0 else { return result }
        if let refusal = result.output.split(whereSeparator: \.isNewline).first(where: { $0.contains(helperRefusal) }) {
            let reason = refusal.trimmingCharacters(in: .whitespaces)
            return CommandResult(status: -1, output: reason + " Open the packaged Spotlight Be Gone app and try again.")
        }
        if result.output.contains("no password was provided") {
            return CommandResult(status: -128, output: "Administrator authentication was not completed.")
        }
        return result
    }

    private static func execute(_ executable: String, _ arguments: [String], timeout: TimeInterval?,
                                extraEnvironment: [String: String] = [:]) async -> CommandResult {
        await withCheckedContinuation { continuation in
            let delivery = CommandDelivery(continuation)
            if let timeout {
                DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + timeout) { [weak delivery] in
                    delivery?.finish(CommandResult(status: -1, output: "The status check timed out."), timedOut: true)
                }
            }
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                let pipe = Pipe()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments
                process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL": "C", "LANG": "C"]
                    .merging(extraEnvironment) { _, requested in requested }
                process.standardOutput = pipe
                process.standardError = pipe
                process.standardInput = FileHandle.nullDevice
                do {
                    try process.run()
                } catch {
                    delivery.finish(CommandResult(status: -1, output: error.localizedDescription))
                    return
                }
                delivery.didLaunch(process)
                // Drain the shared output pipe before waiting, including large process tables.
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                let output = String(decoding: data, as: UTF8.self)
                    .replacingOccurrences(of: "\r", with: "\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                delivery.finish(CommandResult(status: process.terminationStatus, output: output))
            }
        }
    }
}

// A read deadline must release the caller even if macOS is holding a child's filesystem
// operation. Completion and timeout race to claim the continuation exactly once.
private final class CommandDelivery: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<CommandResult, Never>?
    private var child: Process?

    init(_ continuation: CheckedContinuation<CommandResult, Never>) {
        self.continuation = continuation
    }

    func didLaunch(_ process: Process) {
        lock.lock()
        let expired = continuation == nil
        if !expired { child = process }
        lock.unlock()
        if expired { stopRead(process) }
    }

    func finish(_ result: CommandResult, timedOut: Bool = false) {
        lock.lock()
        let pending = continuation
        let process = child
        continuation = nil
        child = nil
        lock.unlock()
        guard let pending else { return }
        pending.resume(returning: result)
        if timedOut, let process { stopRead(process) }
    }

    private func stopRead(_ process: Process) {
        guard process.isRunning else { return }
        let pid = process.processIdentifier
        // Foundation gives the probe its own process group. Stop the disk walk too
        // when the timed-out child is the shell that launched du.
        guard pid > 1 else { return }
        kill(getpgid(pid) == pid ? -pid : pid, SIGKILL)
    }
}
