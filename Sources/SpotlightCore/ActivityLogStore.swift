import Foundation

/// Keeps the newest action-log entries as JSON so the log survives a relaunch.
/// The file is bounded and local; it holds volume names and paths, nothing else.
public enum ActivityLogStore {
    public static let limit = 200

    public static var defaultURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Spotlight Be Gone/Action Log.json", isDirectory: false)
    }

    /// A missing or damaged file is an empty log, and an entry from a newer version
    /// that this version cannot read is skipped on its own.
    public static func load<T: Decodable>(_ type: T.Type, from url: URL) -> [T] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return (try? decoder.decode([Lossy<T>].self, from: data))?.compactMap(\.value) ?? []
    }

    public static func save<T: Encodable>(_ entries: [T], to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(Array(entries.prefix(limit)))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    private struct Lossy<Value: Decodable>: Decodable {
        let value: Value?

        init(from decoder: Decoder) throws {
            value = try? Value(from: decoder)
        }
    }
}
