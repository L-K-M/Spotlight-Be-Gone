import Charts
import SpotlightCore
import SwiftUI

/// The top of the menu bar item's menu: the latest reading and the last ten minutes.
struct MenuBarReading: View {
    @ObservedObject var cpu: CPUMonitor

    private var stale: Bool { cpu.error != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(verbatim: CPUSample.indexerName).fontWeight(.semibold)
                Spacer()
                Text(cpu.history.last.map { Self.percent($0.indexerCPU) } ?? "—")
                    .fontWeight(.semibold).monospacedDigit()
                    .foregroundStyle(stale ? .secondary : .primary)
            }
            if let newest = cpu.history.last { chart(until: newest) }
            Text(Self.summary(sample: cpu.history.last, error: cpu.error))
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16).padding(.vertical, 6)
        .frame(width: 320, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.spoken(history: cpu.history, error: cpu.error))
    }

    private func chart(until newest: CPUSample) -> some View {
        // Grow from one minute to the full window, so a fresh chart is not mostly empty.
        let age = newest.date.timeIntervalSince(cpu.history.first?.date ?? newest.date)
        let span = max(60, min(CPUMonitor.window, age))
        let ceiling = IndexerMarks.ceiling(for: cpu.history)
        return VStack(spacing: 3) {
            Chart { IndexerMarks(samples: cpu.history) }
                .chartXScale(domain: newest.date.addingTimeInterval(-span)...newest.date)
                .chartYScale(domain: 0...ceiling)
                .chartXAxis(.hidden)
                .chartYAxis {
                    AxisMarks(position: .trailing, values: [0, ceiling]) { value in
                        AxisGridLine()
                        if let y = value.as(Double.self) { AxisValueLabel { Text("\(y.formatted())%") } }
                    }
                }
                .frame(height: 64)
            HStack {
                Text("\(Int((span / 60).rounded())) min ago")
                Spacer()
                Text(stale ? "last" : "now")
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        .opacity(stale ? 0.65 : 1)
    }

    static func summary(sample: CPUSample?, error: String?) -> String {
        guard let sample else { return error ?? "Measuring Spotlight CPU…" }
        if let error { return "\(error) Last sample at \(sample.date.formatted(date: .omitted, time: .shortened))." }
        let workers = sample.indexerCount == 1 ? "1 worker" : "\(sample.indexerCount) workers"
        return "\(workers) · \(percent(sample.total)) with all Spotlight processes"
    }

    static func spoken(history: [CPUSample], error: String?) -> String {
        let text = summary(sample: history.last, error: error)
        guard let newest = history.last, let peak = history.map(\.indexerCPU).max() else { return text }
        return "\(CPUSample.indexerName) \(percent(newest.indexerCPU)). \(text). Highest in the last ten minutes: \(percent(peak))."
    }

    static func percent(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1))) + "%"
    }
}
