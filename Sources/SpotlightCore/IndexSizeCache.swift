import Combine
import Foundation

/// Keeps index size readings for the session, so leaving a volume's page does not
/// discard a measurement, in particular one the user authorized as administrator.
@MainActor
public final class IndexSizeCache: ObservableObject {
    /// A reading belongs to one mounted volume and one observed index state. When the
    /// index appears or disappears, the store state changes and the disk is measured again.
    struct Key: Hashable {
        let path: String
        let uuid: String?
        let store: StoreState
    }

    public typealias Measure = @Sendable (Volume, _ authorized: Bool) async -> IndexSizeReading

    @Published private var readings: [Key: IndexSizeReading] = [:]
    private var inFlight: [Key: UUID] = [:]
    private let measureVolume: Measure

    public init(measure: @escaping Measure = { await IndexSizeProbe.measure($0, authorized: $1) }) {
        measureVolume = measure
    }

    static func key(for volume: Volume) -> Key {
        Key(path: volume.path, uuid: volume.uuid, store: volume.store)
    }

    /// The latest reading, or nil while the first measurement runs.
    public func reading(for volume: Volume) -> IndexSizeReading? {
        readings[Self.key(for: volume)]
    }

    public enum Mode: Sendable {
        /// Reuse a complete reading; otherwise measure without privileges.
        case whenNeeded
        /// Measure again without privileges.
        case refresh
        /// Measure as administrator.
        case administrator
    }

    /// Whether a finished change leaves a volume's readings stale. Removing or rebuilding
    /// changes the index, and a rebuild usually leaves its store present, so the store
    /// state alone does not show it. A cancelled change ran nothing and a failed one
    /// stopped with an error, so their readings stay: one may have needed administrator
    /// approval, and Refresh measures again.
    public nonisolated static func changeOutdatesReadings(_ kind: OperationKind, outcome: OperationOutcome) -> Bool {
        guard kind == .eraseIndex || kind == .rebuildIndex else { return false }
        switch outcome {
        case .verified, .requested, .unconfirmed: return true
        case .failed, .cancelled: return false
        }
    }

    /// The index was removed or rebuilt, which can leave its store state unchanged.
    /// Forget every reading for this volume, and ignore measurements still running.
    public func discardReadings(for volume: Volume) {
        let matches = { (key: Key) in key.path == volume.path && key.uuid == volume.uuid }
        for key in readings.keys where matches(key) { readings[key] = nil }
        for key in inFlight.keys where matches(key) { inFlight[key] = nil }
    }

    public func measure(_ volume: Volume, _ mode: Mode = .whenNeeded) async {
        let key = Self.key(for: volume)
        if mode == .whenNeeded {
            // A complete size stays valid until the user refreshes it or the index changes.
            // Restricted or failed readings are retried, since access may have changed.
            if let cached = readings[key], cached.isComplete { return }
            if inFlight[key] != nil { return }
        }
        let id = UUID()
        inFlight[key] = id
        readings[key] = nil
        let result = await measureVolume(volume, mode == .administrator)
        // A newer request for the same volume owns the result.
        guard inFlight[key] == id else { return }
        inFlight[key] = nil
        readings[key] = result
    }
}

extension IndexSizeReading {
    /// True for a reading that reflects the whole index, rather than a denial or failure.
    public var isComplete: Bool {
        switch self {
        case .measured, .empty, .absent: return true
        case .needsAccess, .privacyRestricted, .unavailable: return false
        }
    }
}
