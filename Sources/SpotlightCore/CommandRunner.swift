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
        await execute(executable, arguments, timeout: 10)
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
                    continuation.resume(returning: CommandResult(status: -1, output: error.localizedDescription))
                    return
                }
                let deadline = DispatchWorkItem {
                    if process.isRunning { process.terminate() }
                }
                if let timeout {
                    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: deadline)
                }
                // Drain the shared output pipe before waiting, including large process tables.
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                deadline.cancel()
                let output = String(decoding: data, as: UTF8.self)
                    .replacingOccurrences(of: "\r", with: "\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                continuation.resume(returning: CommandResult(status: process.terminationStatus, output: output))
            }
        }
    }
}
