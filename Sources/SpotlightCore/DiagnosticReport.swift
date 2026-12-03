import Foundation

/// A plain-text account of the read-only state, for bug reports. Volumes are named
/// by mount path; volume identifiers are left out because nothing in the report
/// needs them.
public enum DiagnosticReport {
    public struct Versions: Sendable {
        public let app: String
        public let system: String

        public init(app: String, system: String) {
            self.app = app
            self.system = system
        }
    }

    public static func text(snapshot: Snapshot?, rules: [RememberedDrive], sample: CPUSample?,
                            versions: Versions, now: Date = Date()) -> String {
        var lines = ["Spotlight Be Gone \(versions.app)", "macOS \(versions.system)",
                     "Report \(now.formatted(.iso8601))", ""]
        lines.append("Service")
        if let service = snapshot?.service {
            lines.append("  Runtime: \(service.runtime)\(service.pid.map { " (pid \($0))" } ?? "")")
            lines.append("  Launch policy: \(service.override)")
            lines.append("  SIP: \(service.sip)")
            lines += indented(service.detail, by: 2)
        } else {
            lines.append("  No status has been read yet.")
        }
        lines += ["", "Spotlight CPU"]
        if let sample {
            lines.append("  Sample \(sample.date.formatted(.iso8601)), 100% equals one core")
            if sample.families.isEmpty { lines.append("  No tracked Spotlight processes.") }
            for family in sample.families {
                let processes = family.count == 1 ? "process" : "processes"
                lines.append("  \(singleLine(family.name)): \(family.count) \(processes), \(String(format: "%.1f", family.percent))%")
            }
        } else {
            lines.append("  No sample has been taken yet.")
        }
        lines += ["", "Volumes"]
        if let volumes = snapshot?.volumes, !volumes.isEmpty {
            for volume in volumes {
                lines.append("  \(singleLine(volume.name)) [\(singleLine(volume.path))]")
                lines.append("    Indexing: \(volume.indexing.rawValue)")
                if volume.indexing == .unknown { lines += indented(volume.indexingDetail, by: 6) }
                lines.append("    Index directory: \(volume.store.rawValue.lowercased())")
            }
        } else {
            lines.append("  No volumes have been read yet.")
        }
        lines += ["", "Remembered drives"]
        if rules.isEmpty { lines.append("  None") }
        for rule in rules {
            var facts = ["loaded: \(rule.loaded ? "yes" : "no")"]
            if let status = rule.lastExitStatus { facts.append("last exit: \(status)") }
            if rule.requiresApproval { facts.append("needs approval") }
            if let issue = rule.issue { facts.append("issue: \(singleLine(issue))") }
            lines.append("  \(singleLine(rule.name)): \(facts.joined(separator: ", "))")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func indented(_ text: String, by spaces: Int) -> [String] {
        text.split(whereSeparator: \.isNewline).map { String(repeating: " ", count: spaces) + $0 }
    }

    private static func singleLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ")
    }
}
