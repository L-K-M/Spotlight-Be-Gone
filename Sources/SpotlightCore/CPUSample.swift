import Foundation

public struct CPUFamily: Identifiable, Sendable {
    public let name: String
    public let count: Int
    public let percent: Double
    public var id: String { name }
}

public struct CPUProcess: Identifiable, Sendable {
    public let pid: Int
    public let percent: Double
    public let path: String
    public let family: String
    public var id: Int { pid }
    public var executableName: String { (path as NSString).lastPathComponent }
}

public struct CPUSample: Identifiable, Sendable {
    public static let indexerName = "Spotlight Indexer"
    public let date: Date
    public let families: [CPUFamily]
    public let processes: [CPUProcess]
    public var id: Date { date }
    public var total: Double { families.reduce(0) { $0 + $1.percent } }
    public var indexerCPU: Double { families.first { $0.name == Self.indexerName }?.percent ?? 0 }
    public var indexerCount: Int { families.first { $0.name == Self.indexerName }?.count ?? 0 }

    // Individual processes of one family, busiest first.
    public func processes(inFamily name: String) -> [CPUProcess] {
        processes.filter { $0.family == name }.sorted { $0.percent > $1.percent }
    }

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

    static func family(forPath path: String) -> String? {
        knownExecutables[path]
    }

    public static func read() async throws -> Self {
        let result = await CommandRunner.read("/bin/ps", ["-Aww", "-o", "pid=,pcpu=,comm="])
        return try parse(result)
    }

    // Accepts rows of "pid pcpu comm" from ps and, for tests, legacy
    // "pcpu comm" rows without a pid.
    static func parse(_ result: CommandResult, at date: Date = Date()) throws -> Self {
        guard result.status == 0 else {
            throw CPUReadError.commandFailed(result.status)
        }
        let rows = result.output.split(whereSeparator: \.isNewline)
        guard !rows.isEmpty else { throw CPUReadError.unreadable }

        var totals: [String: (count: Int, percent: Double)] = [:]
        var processes: [CPUProcess] = []
        for row in rows {
            let fields = row.trimmingCharacters(in: .whitespaces).split(maxSplits: 2, whereSeparator: \.isWhitespace)
            let pid: Int?
            let valueField: String
            let pathField: String
            if fields.count >= 3, let parsedPid = Int(fields[0]) {
                pid = parsedPid
                valueField = String(fields[1])
                pathField = String(fields[2])
            } else if fields.count == 3 {
                // Legacy "pcpu comm" row whose path contains a space.
                pid = nil
                valueField = String(fields[0])
                pathField = fields[1...].joined(separator: " ")
            } else if fields.count == 2 {
                pid = nil
                valueField = String(fields[0])
                pathField = String(fields[1])
            } else {
                throw CPUReadError.unreadable
            }
            guard let value = Double(valueField), value.isFinite, value >= 0 else {
                throw CPUReadError.unreadable
            }
            let path = pathField.trimmingCharacters(in: .whitespaces)
            guard let name = family(forPath: path) else { continue }
            let previous = totals[name, default: (0, 0)]
            totals[name] = (previous.count + 1, previous.percent + value)
            if let pid {
                processes.append(CPUProcess(pid: pid, percent: value, path: path, family: name))
            }
        }
        var families: [CPUFamily] = totals.map { name, value in
            CPUFamily(name: name, count: value.count, percent: value.percent)
        }
        families.sort { left, right in
            if left.percent == right.percent { return left.name < right.name }
            return left.percent > right.percent
        }
        return CPUSample(date: date, families: families, processes: processes)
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
