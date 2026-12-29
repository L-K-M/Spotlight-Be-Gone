import Foundation

/// When to measure the CPU: often while the window is visible, less often in the
/// background while only the menu bar item shows a reading.
public struct SamplingSchedule: Sendable {
    private let visibleInterval: TimeInterval
    private let backgroundInterval: TimeInterval
    private var lastStart: ContinuousClock.Instant?

    public init(visibleInterval: TimeInterval = 3, backgroundInterval: TimeInterval = 10) {
        self.visibleInterval = visibleInterval
        self.backgroundInterval = backgroundInterval
    }

    public func interval(visible: Bool) -> TimeInterval {
        visible ? visibleInterval : backgroundInterval
    }

    /// Whether to measure now. A measurement counts from its start, so one that fails
    /// waits for its next turn like any other.
    public mutating func start(at now: ContinuousClock.Instant, visible: Bool, inBackground: Bool) -> Bool {
        let backgroundDue = lastStart.map { now >= $0.advanced(by: .seconds(backgroundInterval)) } ?? true
        guard visible || (inBackground && backgroundDue) else { return false }
        lastStart = now
        return true
    }

    /// When to ask again: after the short interval, so that a window that opens gets a
    /// reading soon, or earlier if a background measurement is due before that.
    public func nextCheck(after now: ContinuousClock.Instant) -> ContinuousClock.Instant {
        let tick = now.advanced(by: .seconds(visibleInterval))
        guard let due = lastStart?.advanced(by: .seconds(backgroundInterval)), due > now else { return tick }
        return min(tick, due)
    }
}
