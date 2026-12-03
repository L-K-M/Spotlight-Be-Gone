import Foundation

/// Reads system state until it stops contradicting a finished change. mdutil and
/// launchctl return before the system has applied the change, so one immediate
/// reading can still show the previous state.
public enum SettlingRead {
    public static func snapshot(attempts: Int = 3, delay: Duration = .seconds(1),
                                until settled: @Sendable (Snapshot) -> Bool,
                                read: @Sendable () async -> Snapshot) async -> Snapshot {
        var observed = await read()
        for _ in 1..<max(attempts, 1) where !settled(observed) {
            try? await Task.sleep(for: delay)
            observed = await read()
        }
        return observed
    }
}
