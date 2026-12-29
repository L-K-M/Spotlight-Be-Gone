import Darwin
import Foundation

func spotlightIndexRelativePaths(for path: String) -> [String] {
    path == "/" ? [".Spotlight-V100", "private/var/db/Spotlight-V100/BootVolume"] : [".Spotlight-V100"]
}

public func spotlightIndexPaths(for path: String) -> [String] {
    let mount = URL(fileURLWithPath: spotlightMount(for: path), isDirectory: true)
    return spotlightIndexRelativePaths(for: path).map { mount.appendingPathComponent($0).path }
}

public enum IndexingState: String, Codable, Sendable {
    case enabled = "Enabled"
    case disabled = "Disabled"
    case searchDisabled = "Indexing & search off"
    // mdutil answers this for every volume while the metadata service is unloaded.
    case serverOff = "Service off"
    case unknown = "Unknown"
}

public enum StoreState: String, Codable, Sendable {
    case present = "Present"
    case absent = "Absent"
    case unknown = "Unknown"
}

public struct Volume: Identifiable, Hashable, Codable, Sendable {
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

    public init(runtime: String, pid: Int?, override: String, sip: String, detail: String) {
        self.runtime = runtime
        self.pid = pid
        self.override = override
        self.sip = sip
        self.detail = detail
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
        let before = mountedFileSystems()
        let result = await CommandRunner.read("/usr/bin/mdutil", ["-a", "-s"])
        let after = mountedFileSystems()
        let statuses = bulkIndexingStatuses(result, mountPaths: Set(before.keys).union(after.keys))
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
                    async let store = storeState(volumePath: path)
                    let target = targetURL.path
                    let status: IndexPolicy
                    if let identity = before[target], after[target] == identity, let observed = statuses[target] {
                        status = observed
                    } else if target.contains(where: \.isNewline) {
                        status = (.unknown, "The disk name spans multiple lines in the mdutil report.")
                    } else {
                        let single = await CommandRunner.read("/usr/bin/mdutil", ["-s", target])
                        status = singleIndexingStatus(single, target: target)
                    }
                    return await Volume(path: path, name: name, uuid: uuid, indexing: status.state,
                                        indexingDetail: status.detail, store: store)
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

    typealias IndexPolicy = (state: IndexingState, detail: String)

    // mdutil can print a mounted disk using its Data-volume alias. Collapse only this
    // known prefix. Startup's "/" and its Data mount have independent Spotlight policy.
    static func bulkIndexingStatuses(_ result: CommandResult, mountPaths: Set<String>) -> [String: IndexPolicy] {
        guard result.status == 0, !mountPaths.isEmpty,
              !mountPaths.contains(where: { $0.contains(where: \.isNewline) }) else { return [:] }
        var sections: [String: [String]] = [:]
        var ambiguous: Set<String> = []
        var current: String?
        for line in result.output.components(separatedBy: .newlines) where !line.isEmpty {
            if line.hasPrefix("/") {
                guard line.hasSuffix(":") else { return [:] }
                let path = String(line.dropLast())
                let mount = path.hasPrefix("/System/Volumes/Data/Volumes/")
                    ? String(path.dropFirst("/System/Volumes/Data".count)) : path
                if sections[mount] != nil { ambiguous.insert(mount) }
                sections[mount] = []
                current = mount
            } else if let current {
                sections[current, default: []].append(line)
            }
        }
        var statuses: [String: IndexPolicy] = [:]
        for (mount, lines) in sections where mountPaths.contains(mount) && !ambiguous.contains(mount) {
            guard lines.count == 1, let line = lines.first, line.first?.isWhitespace == true else { continue }
            let policy = indexingStatus(code: 0, output: line)
            if policy.state != .unknown { statuses[mount] = policy }
        }
        return statuses
    }

    // The report must name the selected volume, or another disk's policy could be taken
    // for it. Only the server-wide "Spotlight server is disabled." may lack a path.
    static func singleIndexingStatus(_ result: CommandResult, target: String) -> IndexPolicy {
        if result.output.split(whereSeparator: \.isNewline).count == 2,
           let observed = bulkIndexingStatuses(result, mountPaths: [target])[target] {
            return observed
        }
        let parsed = indexingStatus(code: result.status, output: result.output)
        let namesAVolume = result.output.split(whereSeparator: \.isNewline).contains { $0.hasPrefix("/") }
        if parsed.state == .serverOff && !namesAVolume { return parsed }

        let detail = parsed.state == .unknown ? parsed.detail
            : "mdutil did not report a recognizable indexing policy for the selected volume."
        return (.unknown, detail)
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
        case "spotlight server is disabled.": return (.serverOff, detail)
        default: return (.unknown, detail)
        }
    }

    // Consult the cached mount table without traversing the disk. A detached volume may
    // leave an empty mountpoint behind, so validate the same filesystem on both sides.
    private struct MountIdentity: Equatable {
        let device: Int32
        let type: Int32
    }

    private static func mountedFileSystems() -> [String: MountIdentity] {
        var buffer: UnsafeMutablePointer<statfs>?
        let count = getmntinfo_r_np(&buffer, MNT_NOWAIT)
        guard let buffer else { return [:] }
        defer { free(buffer) }
        var identities: [String: MountIdentity] = [:]
        for var mount in UnsafeBufferPointer(start: buffer, count: Int(count)) {
            let mountPath = withUnsafeBytes(of: &mount.f_mntonname) { bytes in
                String(decoding: bytes.prefix(while: { $0 != 0 }), as: UTF8.self)
            }
            identities[mountPath] = MountIdentity(device: mount.f_fsid.val.0, type: mount.f_fsid.val.1)
        }
        return identities
    }

    static func storeState(volumePath: String) async -> StoreState {
        let path = spotlightMount(for: volumePath)
        guard let identity = mountedFileSystems()[path] else { return .unknown }
        let candidates = spotlightIndexRelativePaths(for: volumePath)
        let primary = URL(fileURLWithPath: path).appendingPathComponent(candidates[0]).path
        let result = await CommandRunner.read("/usr/bin/stat", ["-f", "%HT %d", primary], timeout: 3)
        let primaryState = storeState(from: result, child: primary, device: identity.device)
        guard mountedFileSystems()[path] == identity else { return .unknown }
        guard primaryState == .absent, let fallback = candidates.dropFirst().first else { return primaryState }

        // Walk the alternate startup store component by component. A symlink, different
        // filesystem, missing search permission or timeout leaves this observation unknown.
        let script = IndexSizeProbe.inspectCandidate + "\n" + #"""
        scan_root=$1
        scan_device=$2
        inspect_candidate "$3" metadata
        """#
        let observation = await CommandRunner.read("/bin/sh", ["-c", script, "SpotlightBeGone", path,
                                                              String(identity.device), fallback], timeout: 3)
        guard mountedFileSystems()[path] == identity, observation.status == 0 else { return .unknown }
        if observation.output == "absent" { return .absent }
        let prefix = "Directory:\(identity.device):"
        guard observation.output.hasPrefix(prefix),
              UInt64(observation.output.dropFirst(prefix.count)) != nil else { return .unknown }
        return .present
    }

    static func storeState(from result: CommandResult, child: String, device: Int32) -> StoreState {
        if result.status == 0, result.output == "Directory \(device)" { return .present }
        if result.status == 1, result.output == "stat: \(child): stat: No such file or directory" { return .absent }
        return .unknown
    }

    private static func serviceInfo() async -> ServiceInfo {
        async let service = CommandRunner.read("/bin/launchctl", ["print", "system/\(serviceLabel)"])
        async let overrides = CommandRunner.read("/bin/launchctl", ["print-disabled", "system"])
        async let protection = CommandRunner.read("/usr/bin/csrutil", ["status"])
        let (job, list, sipResult) = await (service, overrides, protection)
        let runtime = serviceRuntime(code: job.status, output: job.output)
        let policy = serviceOverride(code: list.status, output: list.output)
        let sip = sipState(code: sipResult.status, output: sipResult.output)
        let detail = [runtime.detail, policy.detail, cleanedLines(sipResult.output).first ?? "csrutil returned no status."]
        return ServiceInfo(runtime: runtime.state, pid: runtime.pid, override: policy.state, sip: sip,
                           detail: detail.joined(separator: "\n"))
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
