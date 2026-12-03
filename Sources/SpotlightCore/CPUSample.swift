import Foundation

public struct CPUFamily: Identifiable, Sendable {
    public let name: String
    public let count: Int
    public let percent: Double
    public var id: String { name }
}

// The badge stamp on the CPU page: how busy the Spotlight workers are in the latest sample.
public enum PestLevel: String, Sendable {
    case clear = "All clear"
    case active = "Active"
    case infestation = "Infestation"

    public init(indexerCPU: Double) {
        if indexerCPU < 1 { self = .clear }
        else if indexerCPU < 25 { self = .active }
        else { self = .infestation }
    }
}

public struct CPUSample: Identifiable, Sendable {
    public static let indexerName = "Spotlight Indexer"
    public let date: Date
    public let families: [CPUFamily]
    public var id: Date { date }
    public var total: Double { families.reduce(0) { $0 + $1.percent } }
    public var indexerCPU: Double { families.first { $0.name == Self.indexerName }?.percent ?? 0 }
    public var indexerCount: Int { families.first { $0.name == Self.indexerName }?.count ?? 0 }
    public var pestLevel: PestLevel { PestLevel(indexerCPU: indexerCPU) }

    // ps may report the canonical framework path or its public symlinks.
    private static let knownExecutables: [String: String] = {
        let versioned = "/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/Metadata.framework/Versions/A/Support/"
        let linked = "/System/Library/Frameworks/CoreServices.framework/Frameworks/Metadata.framework/Support/"
        let workers = ["mdworker", "mdworker32", "mdworker_shared"]
        let metadata = workers + ["mds", "mds_stores", "mdsync", "mdwrite",
                        "mdflagwriter", "mdbulkimport", "corespotlightd", "managedcorespotlightd", "coreimportd"]
        var paths: [String: String] = [:]
        for name in metadata {
            let family = workers.contains(name) ? indexerName : name
            paths[versioned + name] = family
            paths[linked + name] = family
        }
        for name in ["spotlightknowledged", "spotlightknowledged.importer", "spotlightknowledged.updater", "spotlightknowledged.graph"] {
            paths["/usr/libexec/" + name] = name
        }
        return paths
    }()

    public static func read() async throws -> Self {
        let result = await CommandRunner.read("/bin/ps", ["-Aww", "-o", "pcpu=,comm="])
        return try parse(result)
    }

    static func parse(_ result: CommandResult, at date: Date = Date()) throws -> Self {
        guard result.status == 0 else {
            throw CPUReadError.commandFailed(result.status)
        }
        let rows = result.output.split(whereSeparator: \.isNewline)
        guard !rows.isEmpty else { throw CPUReadError.unreadable }

        var totals: [String: (count: Int, percent: Double)] = [:]
        for row in rows {
            let fields = row.trimmingCharacters(in: .whitespaces).split(maxSplits: 1, whereSeparator: \.isWhitespace)
            guard fields.count == 2, let value = Double(fields[0]), value.isFinite, value >= 0 else {
                // A malformed row matters only when its command is tracked. Zombies and
                // processes between execs print no command and must not blank the sample.
                if knownExecutables[fields.last.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""] != nil {
                    throw CPUReadError.unreadable
                }
                continue
            }
            let path = fields[1].trimmingCharacters(in: .whitespaces)
            guard let name = knownExecutables[path] else { continue }
            let previous = totals[name, default: (0, 0)]
            totals[name] = (previous.count + 1, previous.percent + value)
        }
        var families: [CPUFamily] = totals.map { name, value in
            CPUFamily(name: name, count: value.count, percent: value.percent)
        }
        // A fixed order keeps a family on the same row from sample to sample.
        families.sort { left, right in
            if (left.name == Self.indexerName) != (right.name == Self.indexerName) { return left.name == Self.indexerName }
            return left.name < right.name
        }
        return CPUSample(date: date, families: families)
    }
}

private enum CPUReadError: LocalizedError {
    case commandFailed(Int32)
    case unreadable

    var errorDescription: String? {
        switch self {
        case .commandFailed(let status):
            return "The system process query exited with status \(status)."
        case .unreadable:
            return "The system returned an unreadable CPU sample."
        }
    }
}
