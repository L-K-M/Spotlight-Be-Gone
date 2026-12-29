import Combine
import Foundation

/// Keeps index size readings for the session, so leaving a volume's page does not
/// discard a measurement, in particular one the user authorized as administrator.
/// A scan can keep a disk busy, so nothing is measured until the user asks.
@MainActor
public final class IndexSizeCache: ObservableObject {
    /// A reading belongs to one mounted volume and one observed index state. When the
    /// index appears or disappears, the store state changes and the reading no longer applies.
    struct Key: Hashable {
        let path: String
        let uuid: String?
        let store: StoreState
    }

    public typealias Measure = @Sendable (Volume, _ authorized: Bool) async -> IndexSizeReading

    @Published private var readings: [Key: IndexSizeReading] = [:]
    @Published private var inFlight: [Key: UUID] = [:]
    private let measureVolume: Measure

    public init(measure: @escaping Measure = { await IndexSizeProbe.measure($0, authorized: $1) }) {
        measureVolume = measure
    }

    static func key(for volume: Volume) -> Key {
        Key(path: volume.path, uuid: volume.uuid, store: volume.store)
    }

    /// The latest reading, or nil if there is none yet. A disk without an index
    /// directory needs no measurement.
    public func reading(for volume: Volume) -> IndexSizeReading? {
        volume.store == .absent ? .absent : readings[Self.key(for: volume)]
    }

    public func isMeasuring(_ volume: Volume) -> Bool {
        inFlight[Self.key(for: volume)] != nil
    }

    public enum Access: Sendable { case user, administrator }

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

    public func measure(_ volume: Volume, as access: Access = .user) async {
        let key = Self.key(for: volume)
        let id = UUID()
        inFlight[key] = id
        readings[key] = nil
        let result = await measureVolume(volume, access == .administrator)
        // A newer request for the same volume owns the result.
        guard inFlight[key] == id else { return }
        inFlight[key] = nil
        readings[key] = result
    }
}
