import Foundation

/// The CPU one process used in a sample, as a percentage of one core.
public struct CPUProcess: Identifiable, Equatable, Sendable {
    public let pid: Int32
    public let executable: String
    public let percent: Double
    public var id: Int32 { pid }
    public var name: String { (executable as NSString).lastPathComponent }
}

public struct CPUFamily: Identifiable, Sendable {
    public let name: String
    /// Busiest first.
    public let processes: [CPUProcess]
    public var id: String { name }
    public var count: Int { processes.count }
    public var percent: Double { processes.reduce(0) { $0 + $1.percent } }

    init(name: String, processes: [CPUProcess]) {
        self.name = name
        self.processes = processes.sorted { ($1.percent, $0.pid) < ($0.percent, $1.pid) }
    }
}

// The badge stamp on the CPU page: how busy the Spotlight workers are in the latest sample.
public enum PestLevel: String, Sendable {
    /// The indexer is quiet and no visible volume lets it work.
    case gone = "Be gone"
    case clear = "All clear"
    case active = "Active"
    case infestation = "Infestation"

    public init(indexerCPU: Double, volumes: [Volume]? = nil) {
        if indexerCPU < 1 { self = Self.allOff(volumes) ? .gone : .clear }
        else if indexerCPU < 25 { self = .active }
        else { self = .infestation }
    }

    // A volume in an unknown state may still be indexed.
    private static func allOff(_ volumes: [Volume]?) -> Bool {
        guard let volumes, !volumes.isEmpty else { return false }
        return volumes.allSatisfy { [.disabled, .searchDisabled, .serverOff].contains($0.indexing) }
    }
}

/// The CPU time one process has used since it started.
public struct ProcessCPUTime: Equatable, Sendable {
    public let pid: Int32
    public let executable: String
    public let seconds: Double

    public init(pid: Int32, executable: String, seconds: Double) {
        self.pid = pid
        self.executable = executable
        self.seconds = seconds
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

    /// CPU used between two process tables, as a percentage of one core.
    ///
    /// ps reports %cpu as a decaying average over up to a minute, which flattens short
    /// spikes and outlives them. The difference between two cumulative CPU times is
    /// exact. A process missing from the earlier table started inside the interval, so
    /// its whole counter counts; the same holds when a PID now names another executable
    /// or its counter went backwards, because a new process has taken the PID. A row
    /// that printed no command earlier matches any command now: the counter check
    /// still decides whether the PID was reused.
    public static func delta(from earlier: [ProcessCPUTime], to later: [ProcessCPUTime],
                             over interval: TimeInterval, at date: Date = Date()) -> CPUSample {
        guard interval > 0 else { return CPUSample(date: date, families: []) }
        let before = Dictionary(earlier.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        var members: [String: [CPUProcess]] = [:]
        for process in later {
            guard let family = knownExecutables[process.executable] else { continue }
            var used = process.seconds
            if let previous = before[process.pid],
               previous.executable.isEmpty || previous.executable == process.executable,
               process.seconds >= previous.seconds {
                used -= previous.seconds
            }
            members[family, default: []].append(CPUProcess(pid: process.pid, executable: process.executable,
                                                           percent: used / interval * 100))
        }
        var families = members.map { CPUFamily(name: $0, processes: $1) }
        // A fixed order keeps a family on the same row from sample to sample.
        families.sort { left, right in
            if (left.name == Self.indexerName) != (right.name == Self.indexerName) { return left.name == Self.indexerName }
            return left.name < right.name
        }
        return CPUSample(date: date, families: families)
    }
}

/// The process table `ps` prints, with the CPU time each process has accumulated.
public enum ProcessCPUReader {
    /// Only `ps` can read the CPU time of the system's own Spotlight daemons, which
    /// run as root and as `_mds_stores`; proc_pidinfo refuses them without an Apple
    /// entitlement. One run costs about 30 ms on a Mac with 900 processes.
    public static func read() async throws -> [ProcessCPUTime] {
        try parse(await CommandRunner.read("/bin/ps", ["-Aww", "-o", "pid=,time=,comm="]))
    }

    static func parse(_ result: CommandResult) throws -> [ProcessCPUTime] {
        guard result.status == 0 else {
            throw CPUReadError.commandFailed(result.status)
        }
        var processes: [ProcessCPUTime] = []
        for row in result.output.split(whereSeparator: \.isNewline) {
            let fields = row.trimmingCharacters(in: .whitespaces).split(maxSplits: 2, whereSeparator: \.isWhitespace)
            // Zombies and processes between execs print no command. Their PID and CPU
            // time still count, so the next sample does not mistake them for new.
            guard fields.count >= 2, let pid = Int32(fields[0]), let seconds = cpuSeconds(fields[1]) else { continue }
            processes.append(ProcessCPUTime(pid: pid, executable: fields.count == 3 ? String(fields[2]) : "", seconds: seconds))
        }
        guard !processes.isEmpty else { throw CPUReadError.unreadable }
        return processes
    }

    /// ps prints accumulated CPU time as minutes:seconds.hundredths. The minutes are
    /// not bounded by an hour: a daemon up for weeks shows "597:56.23". A seconds field
    /// of 60 or more would be another format, which is rejected rather than misread.
    static func cpuSeconds(_ field: Substring) -> Double? {
        let parts = field.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let minutes = Double(parts[0]), let seconds = Double(parts[1]),
              minutes.isFinite, seconds.isFinite, minutes >= 0, seconds >= 0, seconds < 60 else { return nil }
        return minutes * 60 + seconds
    }
}

enum CPUReadError: LocalizedError {
    case commandFailed(Int32)
    case unreadable

    var errorDescription: String? {
        switch self {
        case .commandFailed(let status):
            return "The system process query exited with status \(status)."
        case .unreadable:
            return "The system returned an unreadable process table."
        }
    }
}
