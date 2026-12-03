import Foundation

public struct CPUFamily: Identifiable, Sendable {
    public let name: String
    public let count: Int
    public let percent: Double
    public var id: String { name }
}

public struct CPUSample: Identifiable, Sendable {
    public static let indexerName = "Spotlight Indexer"
    public let date: Date
    public let families: [CPUFamily]
    public var id: Date { date }
    public var total: Double { families.reduce(0) { $0 + $1.percent } }
    public var indexerCPU: Double { families.first { $0.name == Self.indexerName }?.percent ?? 0 }
    public var indexerCount: Int { families.first { $0.name == Self.indexerName }?.count ?? 0 }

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

    // Cumulative CPU time and elapsed time let a sampler measure the CPU each
    // process used between two samples. %cpu is ps's decaying average over up to
    // a minute; it is kept only for a process that has no usable earlier reading.
    static let psArguments = ["-Aww", "-o", "pid=,etime=,time=,pcpu=,comm="]

    /// The monitor samples every three seconds while the window is visible. A
    /// longer gap means the window was hidden; averaging over it would not be the
    /// short interval the page describes, so such a baseline is not used. The
    /// CPU page starts a new history after the same gap.
    public static let maximumInterval: Double = 10

    struct ProcessRow: Equatable {
        let pid: Int32
        let elapsed: Double
        let cpuTime: Double
        let decayedPercent: Double
        let path: String
    }

    struct Baseline: Sendable {
        struct Process: Sendable {
            let path: String
            let cpuTime: Double
        }
        let uptime: Double
        let processes: [Int32: Process]
    }

    /// Measures tracked processes against `baseline`, the previous reading.
    /// `uptime` must come from a monotonic clock, such as `systemUptime`.
    static func sample(from result: CommandResult, at date: Date, uptime: Double,
                       after baseline: Baseline?) throws -> (sample: Self, baseline: Baseline) {
        let rows = try rows(from: result)
        let interval = baseline.map { uptime - $0.uptime }.flatMap { $0 > 0 && $0 <= maximumInterval ? $0 : nil }
        var totals: [String: (count: Int, percent: Double)] = [:]
        var seen: [Int32: Baseline.Process] = [:]
        for row in rows {
            guard let name = knownExecutables[row.path] else { continue }
            seen[row.pid] = Baseline.Process(path: row.path, cpuTime: row.cpuTime)
            let percent = percentage(of: row, since: baseline, interval: interval)
            let previous = totals[name, default: (0, 0)]
            totals[name] = (previous.count + 1, previous.percent + percent)
        }
        var families: [CPUFamily] = totals.map { name, value in
            CPUFamily(name: name, count: value.count, percent: value.percent)
        }
        families.sort { left, right in
            if left.percent == right.percent { return left.name < right.name }
            return left.percent > right.percent
        }
        return (CPUSample(date: date, families: families), Baseline(uptime: uptime, processes: seen))
    }

    private static func percentage(of row: ProcessRow, since baseline: Baseline?, interval: Double?) -> Double {
        guard let interval, let baseline else { return row.decayedPercent }
        if let before = baseline.processes[row.pid], before.path == row.path, row.cpuTime >= before.cpuTime {
            return (row.cpuTime - before.cpuTime) / interval * 100
        }
        // Started since the previous reading (etime has one-second resolution), so
        // all of its CPU time falls inside this interval. A reused PID counts here too.
        if row.elapsed <= interval + 1 {
            return row.cpuTime / interval * 100
        }
        return row.decayedPercent
    }

    // A warning line from ps must not discard every other process. Fail only
    // when ps failed or no row is readable.
    static func rows(from result: CommandResult) throws -> [ProcessRow] {
        guard result.status == 0 else {
            throw CPUReadError.commandFailed(result.status)
        }
        let rows = result.output.split(whereSeparator: \.isNewline).compactMap(row)
        guard !rows.isEmpty else { throw CPUReadError.unreadable }
        return rows
    }

    private static func row(_ line: Substring) -> ProcessRow? {
        let fields = line.trimmingCharacters(in: .whitespaces).split(maxSplits: 4, whereSeparator: \.isWhitespace)
        guard fields.count == 5, let pid = Int32(fields[0]), pid >= 0,
              let elapsed = elapsedSeconds(fields[1]), let cpuTime = cpuSeconds(fields[2]),
              let percent = Double(fields[3]), percent.isFinite, percent >= 0 else { return nil }
        let path = fields[4].trimmingCharacters(in: .whitespaces)
        guard !path.isEmpty else { return nil }
        return ProcessRow(pid: pid, elapsed: elapsed, cpuTime: cpuTime, decayedPercent: percent, path: path)
    }

    /// `etime`: `[[dd-]hh:]mm:ss`.
    static func elapsedSeconds(_ text: Substring) -> Double? {
        var days = 0.0
        var clock = text
        if let dash = text.firstIndex(of: "-") {
            guard let value = Double(text[..<dash]), value >= 0 else { return nil }
            days = value
            clock = text[text.index(after: dash)...]
        }
        guard let seconds = clockSeconds(clock, allowsFraction: false) else { return nil }
        return days * 86_400 + seconds
    }

    /// `time`: minutes and seconds with hundredths (`424:40.51`); hours are accepted too.
    static func cpuSeconds(_ text: Substring) -> Double? {
        clockSeconds(text, allowsFraction: true)
    }

    private static func clockSeconds(_ text: Substring, allowsFraction: Bool) -> Double? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count) else { return nil }
        var total = 0.0
        for (index, part) in parts.enumerated() {
            let last = index == parts.count - 1
            guard !part.isEmpty, part.allSatisfy({ $0.isASCII && ($0.isNumber || (last && allowsFraction && $0 == ".")) }),
                  let value = Double(part), value.isFinite else { return nil }
            if index > 0 && value >= 60 { return nil }
            total = total * 60 + value
        }
        return total
    }
}

/// Keeps the previous `ps` reading so each sample reports the CPU time used
/// since the last one, as Activity Monitor does, instead of a decaying average.
public actor CPUSampler {
    private var baseline: CPUSample.Baseline?

    public init() {}

    public func next() async throws -> CPUSample {
        let result = await CommandRunner.read("/bin/ps", CPUSample.psArguments)
        let measured = try CPUSample.sample(from: result, at: Date(), uptime: ProcessInfo.processInfo.systemUptime,
                                            after: baseline)
        baseline = measured.baseline
        return measured.sample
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
