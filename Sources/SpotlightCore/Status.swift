import Darwin
import Foundation

public enum IndexingState: String, Sendable {
    case enabled = "Enabled"
    case disabled = "Disabled"
    case searchDisabled = "Indexing & search off"
    case unknown = "Unknown"
}

public enum StoreState: String, Sendable {
    case present = "Present"
    case absent = "Absent"
    case unknown = "Unknown"
}

public struct Volume: Identifiable, Hashable, Sendable {
    public let path: String
    public let name: String
    public let uuid: String?
    public let indexing: IndexingState
    public let indexingDetail: String
    public let store: StoreState
    public var id: String { path }

    public init(path: String, name: String, uuid: String?, indexing: IndexingState, indexingDetail: String, store: StoreState) {
        self.path = path
        self.name = name
        self.uuid = uuid
        self.indexing = indexing
        self.indexingDetail = indexingDetail
        self.store = store
    }
}

public struct ServiceInfo: Sendable {
    public let runtime: String
    public let pid: Int?
    public let override: String
    public let sip: String
    public let detail: String
    public let workerCount: Int?
    public let workerCPU: Double?

    public init(runtime: String, pid: Int?, override: String, sip: String, detail: String,
                workerCount: Int? = nil, workerCPU: Double? = nil) {
        self.runtime = runtime
        self.pid = pid
        self.override = override
        self.sip = sip
        self.detail = detail
        self.workerCount = workerCount
        self.workerCPU = workerCPU
    }
}

public struct Snapshot: Sendable {
    public let volumes: [Volume]
    public let service: ServiceInfo
    public let date: Date

    public init(volumes: [Volume], service: ServiceInfo, date: Date) {
        self.volumes = volumes
        self.service = service
        self.date = date
    }
}

public enum StatusProbe {
    static let serviceLabel = "com.apple.metadata.mds"

    public static func read() async -> Snapshot {
        async let service = serviceInfo()
        let volumes = await readVolumes()
        return await Snapshot(volumes: volumes, service: service, date: Date())
    }

    private static func readVolumes() async -> [Volume] {
        let keys: Set<URLResourceKey> = [.volumeNameKey, .volumeUUIDStringKey, .volumeIsLocalKey, .volumeIsBrowsableKey]
        let mounted = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys),
                                                            options: [.skipHiddenVolumes]) ?? []
        let root = URL(fileURLWithPath: "/", isDirectory: true)
        let urls = [root] + mounted.filter { $0.path != "/" }
        return await withTaskGroup(of: Volume.self) { group in
            for url in urls {
                let path = url.path
                let values = try? url.resourceValues(forKeys: keys)
                guard path == "/" || (values?.volumeIsLocal == true && values?.volumeIsBrowsable == true) else { continue }
                let name = values?.volumeName ?? (path == "/" ? "Startup disk" : url.lastPathComponent)
                let targetURL = URL(fileURLWithPath: spotlightMount(for: path), isDirectory: true)
                let uuid = (try? targetURL.resourceValues(forKeys: [.volumeUUIDStringKey]))?.volumeUUIDString
                group.addTask {
                    let result = await CommandRunner.read("/usr/bin/mdutil", ["-s", spotlightMount(for: path)])
                    let status = indexingStatus(code: result.status, output: result.output)
                    return Volume(path: path, name: name, uuid: uuid, indexing: status.state,
                                  indexingDetail: status.detail, store: storeState(volumePath: path))
                }
            }
            var volumes: [Volume] = []
            for await volume in group { volumes.append(volume) }
            return volumes.sorted {
                if $1.path == "/" { return false }
                if $0.path == "/" { return true }
                let order = $0.name.localizedStandardCompare($1.name)
                return order == .orderedSame ? $0.path < $1.path : order == .orderedAscending
            }
        }
    }

    static func indexingStatus(code: Int32, output: String) -> (state: IndexingState, detail: String) {
        let lines = cleanedLines(output).filter { !$0.hasSuffix(":") }
        let detail = lines.joined(separator: "\n")
        guard code == 0, lines.count == 1 else {
            return (.unknown, detail.isEmpty ? "mdutil returned no indexing status (exit \(code))." : detail)
        }
        switch lines[0].lowercased() {
        case "indexing enabled.", "indexing and searching enabled.": return (.enabled, detail)
        case "indexing disabled.": return (.disabled, detail)
        case "indexing and searching disabled.": return (.searchDisabled, detail)
        default: return (.unknown, detail)
        }
    }

    // Hold the mount open while checking its directory entry, including when a disk is ejected.
    // On supported macOS systems, the startup disk's writable metadata lives on the Data volume.
    static func storeState(volumePath: String) -> StoreState {
        let path = spotlightMount(for: volumePath)
        let fd = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard fd >= 0 else { return .unknown }
        defer { close(fd) }
        var fileSystem = statfs()
        guard fstatfs(fd, &fileSystem) == 0 else { return .unknown }
        let mount = withUnsafeBytes(of: &fileSystem.f_mntonname) { bytes in
            String(decoding: bytes.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
        guard mount == path else { return .unknown }
        var info = stat()
        let result = fstatat(fd, ".Spotlight-V100", &info, AT_SYMLINK_NOFOLLOW)
        if result != 0 { return errno == ENOENT ? .absent : .unknown }
        return (info.st_mode & S_IFMT) == S_IFDIR ? .present : .unknown
    }

    private static func serviceInfo() async -> ServiceInfo {
        async let service = CommandRunner.read("/bin/launchctl", ["print", "system/\(serviceLabel)"])
        async let overrides = CommandRunner.read("/bin/launchctl", ["print-disabled", "system"])
        async let protection = CommandRunner.read("/usr/bin/csrutil", ["status"])
        async let processes = try? CPUSample.read()
        let (job, list, sipResult, ps) = await (service, overrides, protection, processes)
        let runtime = serviceRuntime(code: job.status, output: job.output)
        let policy = serviceOverride(code: list.status, output: list.output)
        let sip = sipState(code: sipResult.status, output: sipResult.output)
        let detail = [runtime.detail, policy.detail, cleanedLines(sipResult.output).first ?? "csrutil returned no status."]
        return ServiceInfo(runtime: runtime.state, pid: runtime.pid, override: policy.state, sip: sip,
                           detail: detail.joined(separator: "\n"), workerCount: ps?.indexerCount, workerCPU: ps?.indexerCPU)
    }

    static func serviceRuntime(code: Int32, output: String) -> (state: String, pid: Int?, detail: String) {
        if code != 0 {
            if output.contains("Could not find service \"\(serviceLabel)\" in domain for system") {
                return ("Unloaded", nil, "launchctl could not find the service in the system domain.")
            }
            return ("Unknown", nil, diagnostic(output, fallback: "launchctl could not read the service (exit \(code))."))
        }
        let lines = output.components(separatedBy: .newlines)
        guard let header = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "system/\(serviceLabel) = {" }),
              let firstProperty = lines.dropFirst(header + 1).first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
        else { return ("Unknown", nil, "launchctl returned an unrecognized service record.") }
        let indent = firstProperty.prefix(while: { $0.isWhitespace })
        var state: String?
        var pid: Int?
        for line in lines.dropFirst(header + 1) {
            if line == "}" { break }
            guard line.prefix(while: { $0.isWhitespace }) == indent else { continue }
            let field = line.dropFirst(indent.count)
            if field.hasPrefix("state = ") { state = String(field.dropFirst("state = ".count)) }
            if field.hasPrefix("pid = ") { pid = Int(field.dropFirst("pid = ".count)) }
        }
        let detail = state.map { "launchctl reported state “\($0)”." } ?? "launchctl found the service in the system domain."
        return (state == "running" ? "Running" : "Loaded", pid, detail)
    }

    static func serviceOverride(code: Int32, output: String) -> (state: String, detail: String) {
        guard code == 0 else {
            return ("Unknown", diagnostic(output, fallback: "launchctl could not read the override list (exit \(code))."))
        }
        let lines = cleanedLines(output)
        guard let start = lines.firstIndex(of: "disabled services = {"),
              let end = lines[(start + 1)...].firstIndex(of: "}") else {
            return ("Unknown", "launchctl returned an unrecognized override list.")
        }
        for line in lines[(start + 1)..<end] {
            let pair = line.components(separatedBy: "=>").map { $0.trimmingCharacters(in: .whitespaces) }
            guard pair.first == "\"\(serviceLabel)\"" else { continue }
            guard pair.count == 2 else { return ("Unknown", line) }
            switch pair[1] {
            case "true", "disabled": return ("Disabled", line)
            case "false", "enabled": return ("Enabled", line)
            default: return ("Unknown", line)
            }
        }
        return ("System default", "The system override list has no entry for \(serviceLabel).")
    }

    static func sipState(code: Int32, output: String) -> String {
        guard code == 0, let line = cleanedLines(output).first?.lowercased(),
              line.hasPrefix("system integrity protection status:") else { return "Unknown" }
        if line.contains("custom configuration") { return "Custom" }
        switch line {
        case "system integrity protection status: enabled.": return "Enabled"
        case "system integrity protection status: disabled.": return "Disabled"
        default: return "Unknown"
        }
    }

    private static func cleanedLines(_ output: String) -> [String] {
        output.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private static func diagnostic(_ output: String, fallback: String) -> String {
        let text = cleanedLines(output).prefix(2).joined(separator: " ")
        return text.isEmpty ? fallback : text
    }
}
