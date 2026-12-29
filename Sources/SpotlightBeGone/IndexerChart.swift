import Charts
import SpotlightCore
import SwiftUI

/// The indexer's CPU over time as a filled line that ends in a dot at the newest sample.
/// The CPU page and the menu bar item draw the same marks at their own size and time span.
struct IndexerMarks: ChartContent {
    let samples: [CPUSample]

    var body: some ChartContent {
        ForEach(samples) { sample in
            AreaMark(x: .value("Time", sample.date), y: .value("Indexer CPU", sample.indexerCPU))
                .foregroundStyle(LinearGradient(colors: [.leaf.opacity(0.28), .leaf.opacity(0.02)],
                                                startPoint: .top, endPoint: .bottom))
            LineMark(x: .value("Time", sample.date), y: .value("Indexer CPU", sample.indexerCPU))
                .foregroundStyle(Color.leaf).lineStyle(StrokeStyle(lineWidth: 2))
        }
        if let newest = samples.last {
            PointMark(x: .value("Time", newest.date), y: .value("Indexer CPU", newest.indexerCPU))
                .foregroundStyle(Color.leaf).symbolSize(22)
        }
    }

    /// A round top for the scale, so the axis does not move with every sample.
    static func ceiling(for samples: [CPUSample]) -> Double {
        let peak = samples.map(\.indexerCPU).max() ?? 0
        return [5.0, 10, 25, 50, 100].first(where: { $0 >= peak }) ?? (ceil(peak / 100) * 100)
    }
}
