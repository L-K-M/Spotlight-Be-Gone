import Foundation

/// How the CPU page's pest-control badge reacts to Spotlight.
public enum PestMood: Equatable, Sendable {
    /// The indexer used CPU in the last few samples. `intensity` (0...1) sets the pace.
    case scurrying(intensity: Double)
    /// The indexer is quiet, or nothing has been measured yet.
    case resting
    /// Every visible volume reports indexing off.
    case gone

    /// The indexer average, in percent of one core, at which the bug starts to run.
    static let busyThreshold = 5.0

    /// Averages the given samples (the caller passes the last few) so the mood
    /// does not flip on every reading. A volume in an unknown state keeps the bug
    /// from being declared gone.
    public static func from(recentIndexerCPU: [Double], volumes: [Volume]?) -> PestMood {
        if let volumes, !volumes.isEmpty,
           volumes.allSatisfy({ $0.indexing == .disabled || $0.indexing == .searchDisabled }) {
            return .gone
        }
        let readings = recentIndexerCPU.filter { $0.isFinite && $0 >= 0 }
        guard !readings.isEmpty else { return .resting }
        let average = readings.reduce(0, +) / Double(readings.count)
        return average >= busyThreshold ? .scurrying(intensity: min(average / 100, 1)) : .resting
    }
}
