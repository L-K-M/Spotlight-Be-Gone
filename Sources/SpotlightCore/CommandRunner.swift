import Darwin
import Foundation

public struct CommandResult: Sendable {
    public let status: Int32
    public let output: String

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
    static func authorize(_ arguments: [String]) async -> CommandResult {
        let script = """
        on run argv
            set commandParts to {}
            repeat with arg in argv
                set end of commandParts to quoted form of (contents of arg)
            end repeat
            set AppleScript's text item delimiters to " "
            set commandLine to commandParts as text
            with timeout of 86400 seconds
                return do shell script commandLine with administrator privileges
            end timeout
        end run
        """
        return await execute("/usr/bin/osascript", ["-e", script, "--"] + arguments, timeout: nil)
    }

    private static func execute(_ executable: String, _ arguments: [String], timeout: TimeInterval?) async -> CommandResult {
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
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
    }
}
