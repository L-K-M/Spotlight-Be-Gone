import Foundation

/// How busy the Spotlight indexer is right now, in pest-control terms.
/// 100% CPU equals one core, matching the CPU activity page.
public enum PestLevel: String, Sendable, CaseIterable {
    case quiet = "Quiet"
    case nuisance = "Nuisance"
    case swarm = "Infestation"

    public var symbol: String {
        switch self {
        case .quiet: return "leaf"
        case .nuisance: return "ladybug"
        case .swarm: return "ladybug.fill"
        }
    }

    public var explanation: String {
        switch self {
        case .quiet: return "The Spotlight indexer is below a quarter of one core."
        case .nuisance: return "The Spotlight indexer is using a noticeable share of one core."
        case .swarm: return "The Spotlight indexer is using more than one full core. Turn off indexing on a volume to make it stop."
        }
    }

    /// Classify one indexer CPU reading. One core is 100%.
    public static func classify(indexerCPU percent: Double) -> PestLevel {
        guard percent.isFinite else { return .quiet }
        if percent >= 100 { return .swarm }
        if percent >= 25 { return .nuisance }
        return .quiet
    }

    /// Classify a run of recent samples: the highest level seen over the last
    /// `window` samples, so a single spike still registers but one quiet sample
    /// does not clear an ongoing swarm.
    public static func sustained(indexerCPU samples: [Double], window: Int = 5) -> PestLevel {
        let recent = samples.suffix(max(1, window))
        return recent.map(classify(indexerCPU:)).max(by: { $0.severity < $1.severity }) ?? .quiet
    }

    public var severity: Int {
        switch self {
        case .quiet: return 0
        case .nuisance: return 1
        case .swarm: return 2
        }
    }
}
