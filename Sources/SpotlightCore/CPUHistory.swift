import Foundation

/// The recent CPU samples and the process table the next one is measured against.
public struct CPUHistory: Sendable {
    /// When a process table was read, on two clocks. The date is for display. Intervals
    /// use the continuous clock, which keeps counting during sleep and does not jump
    /// when the date is corrected.
    public struct Moment: Sendable {
        public let date: Date
        public let instant: ContinuousClock.Instant

        public init(date: Date = Date(), instant: ContinuousClock.Instant = .now) {
            self.date = date
            self.instant = instant
        }
    }

    public private(set) var samples: [CPUSample] = []
    private let window: TimeInterval
    private var baseline: (processes: [ProcessCPUTime], moment: Moment, cadence: TimeInterval)?

    /// Keeps samples from the last `window` seconds.
    public init(window: TimeInterval) {
        self.window = window
    }

    /// The samples from the `seconds` before the newest one.
    public static func samples(_ samples: [CPUSample], within seconds: TimeInterval) -> [CPUSample] {
        guard let newest = samples.last else { return [] }
        let oldest = newest.date.addingTimeInterval(-seconds)
        return samples.filter { $0.date >= oldest }
    }

    /// Adds the CPU used since the previous table. After two intervals, as when the
    /// window stays hidden or the Mac sleeps, that table is too old to describe the
    /// present, so this reading only starts a new history. The slower of the two
    /// cadences counts: closing the window switches from three seconds to ten.
    public mutating func record(_ processes: [ProcessCPUTime], at moment: Moment, cadence: TimeInterval) {
        defer { baseline = (processes, moment, cadence) }
        guard let baseline else { return }

        let interval = baseline.moment.instant.duration(to: moment.instant) / .seconds(1)
        guard interval > 0, interval <= 2 * max(baseline.cadence, cadence) else {
            samples.removeAll()
            return
        }

        // The chart places samples by date. After the clock was corrected, earlier
        // dates no longer line up with this one.
        let dateStep = moment.date.timeIntervalSince(baseline.moment.date)
        if abs(dateStep - interval) > 1 { samples.removeAll() }

        let oldest = moment.date.addingTimeInterval(-window)
        samples.removeAll { $0.date < oldest }
        samples.append(CPUSample.delta(from: baseline.processes, to: processes, over: interval, at: moment.date))
    }
}
