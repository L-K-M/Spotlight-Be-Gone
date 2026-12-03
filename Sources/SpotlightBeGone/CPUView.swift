import AppKit
import Charts
import SpotlightCore
import SwiftUI

struct CPUView: View {
    @ObservedObject var monitor: CPUMonitor
    let snapshot: Snapshot?
    let selectVolume: (Volume) -> Void

    private var latest: CPUSample? { monitor.error == nil ? monitor.history.last : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PageHeader(symbol: "waveform.path.ecg", title: "CPU activity",
                       subtitle: "Track the Spotlight workers that App Tamer groups under “Spotlight Indexer”.",
                       showsMascot: true, pestLevel: latest?.pestLevel)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    MetricCard(title: "Spotlight Indexer", value: percentage(latest?.indexerCPU),
                               symbol: "ladybug", tint: .leaf)
                    MetricCard(title: "Tracked Spotlight total", value: percentage(latest?.total),
                               symbol: "cpu", tint: .blue)
                }
                volumeChips
                Text("Recent CPU use refreshes every 3 seconds while the window is visible. 100% equals one CPU core.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ActionGroup(title: "Indexer CPU · last minute") {
                historyChart.padding(14)
            }
            ActionGroup(title: "Process breakdown") {
                breakdown
            }
        }
    }

    @ViewBuilder
    private var historyChart: some View {
        if let newest = monitor.history.last {
            // Grow the window with the first minute of history so a fresh chart is not mostly empty.
            let span = max(6, min(60, newest.date.timeIntervalSince(monitor.history.first?.date ?? newest.date)))
            let start = newest.date.addingTimeInterval(-span)
            let peak = monitor.history.map(\.indexerCPU).max() ?? 0
            let ceiling = [5.0, 10, 25, 50, 100].first(where: { $0 >= peak }) ?? (ceil(peak / 100) * 100)
            VStack(alignment: .leading, spacing: 8) {
                Chart {
                    ForEach(monitor.history) { sample in
                        AreaMark(x: .value("Time", sample.date), y: .value("Indexer CPU", sample.indexerCPU))
                            .foregroundStyle(LinearGradient(colors: [.leaf.opacity(0.28), .leaf.opacity(0.02)],
                                                            startPoint: .top, endPoint: .bottom))
                        LineMark(x: .value("Time", sample.date), y: .value("Indexer CPU", sample.indexerCPU))
                            .foregroundStyle(Color.leaf).lineStyle(StrokeStyle(lineWidth: 2))
                    }
                    PointMark(x: .value("Time", newest.date), y: .value("Indexer CPU", newest.indexerCPU))
                        .foregroundStyle(Color.leaf).symbolSize(22)
                }
                .chartXScale(domain: start...newest.date)
                .chartYScale(domain: 0...ceiling)
                .chartXAxis {
                    AxisMarks(values: [start, newest.date.addingTimeInterval(-span / 2), newest.date]) { value in
                        AxisTick()
                        if let date = value.as(Date.self) {
                            // Edge labels hang inward so the newest tick's label is not clipped.
                            let anchor: UnitPoint = date == newest.date ? .topTrailing : date == start ? .topLeading : .top
                            AxisValueLabel(anchor: anchor) { Text(ageLabel(newest.date.timeIntervalSince(date))) }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: [0, ceiling / 2, ceiling]) { value in
                        AxisGridLine()
                        if let y = value.as(Double.self) {
                            AxisValueLabel { Text("\(y.formatted())%") }
                        }
                    }
                }
                .frame(height: 100)
                .accessibilityLabel("Spotlight Indexer CPU history")

                if let error = monitor.error {
                    // The axis labels the newest sample "now". Keep its time visible when
                    // sampling fails, so the chart does not pass off old samples as current.
                    Text("\(error) The chart ends at the last sample, taken at \(newest.date.formatted(date: .omitted, time: .standard)).")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Latest sample at \(newest.date.formatted(date: .omitted, time: .standard))")
                        .foregroundStyle(.secondary)
                }
            }.font(.caption)
        } else {
            Text(monitor.error ?? "Measuring CPU activity…")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 70)
        }
    }

    @ViewBuilder
    private var breakdown: some View {
        if let latest, !latest.families.isEmpty {
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 8) {
                GridRow {
                    Text("Process family").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Share").gridColumnAlignment(.leading)
                    Text("Count").gridColumnAlignment(.trailing)
                    Text("CPU").gridColumnAlignment(.trailing)
                }.foregroundStyle(.secondary).font(.caption)
                Divider().gridCellUnsizedAxes(.horizontal)
                ForEach(latest.families) { family in
                    GridRow {
                        Text(verbatim: family.name).lineLimit(1).truncationMode(.middle)
                            .font(family.name == CPUSample.indexerName ? .body.weight(.semibold) : .system(.callout, design: .monospaced))
                            .accessibilityLabel("\(family.name), \(family.count) processes, \(percentage(family.percent)) CPU")
                        ShareBar(fraction: latest.total > 0 ? family.percent / latest.total : 0)
                            .frame(width: 110).padding(.vertical, 3)
                        Text(verbatim: String(family.count)).accessibilityHidden(true)
                        Text(verbatim: percentage(family.percent)).accessibilityHidden(true)
                    }
                    .monospacedDigit()
                }
            }.padding(14)
        } else {
            Text(latest != nil ? "No monitored Spotlight processes are running." : "Waiting for a CPU sample.")
                .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(14)
        }
    }

    // The volumes fit on one line under the figures, so the process table stays in
    // view at the default window size.
    @ViewBuilder
    private var volumeChips: some View {
        let enabled = snapshot?.volumes.filter { $0.indexing == .enabled } ?? []
        if enabled.isEmpty {
            Text(snapshot == nil ? "Checking volume indexing…" : "No visible volume reports indexing enabled.")
                .font(.caption).foregroundStyle(.secondary)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), alignment: .leading)], alignment: .leading, spacing: 6) {
                ForEach(enabled) { volume in
                    Button { selectVolume(volume) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: volume.path == "/" ? "internaldrive" : "externaldrive")
                                .foregroundStyle(Color.leaf).font(.callout)
                            Text(verbatim: volume.name).lineLimit(1).truncationMode(.middle)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Color.cardFill, in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.fieldRule))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Manage indexing on \(volume.name)")
                    .accessibilityLabel("Manage indexing on \(volume.name)")
                }
            }
        }
    }

    // Ages instead of clock times: a minute:second tick such as "24:00" reads as a time of day.
    private func ageLabel(_ secondsAgo: TimeInterval) -> String {
        let seconds = Int(secondsAgo.rounded())
        return seconds == 0 ? "now" : "\u{2212}\(seconds) s"
    }

    private func percentage(_ value: Double?) -> String {
        guard let value else { return "—" }
        return value.formatted(.number.precision(.fractionLength(1))) + "%"
    }

}

// Each family's share of the tracked CPU; rows keep their place, so the bar carries the magnitude.
private struct ShareBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.fieldRule.opacity(0.35))
                if fraction > 0 {
                    Capsule().fill(Color.leaf).frame(width: max(4, proxy.size.width * fraction))
                }
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

@MainActor
final class CPUMonitor: ObservableObject {
    private static let visibleInterval: TimeInterval = 3
    private static let backgroundInterval: TimeInterval = 10
    private static let window: TimeInterval = 60

    @Published private(set) var history: [CPUSample] = []
    @Published private(set) var error: String?
    // Each sample is the CPU used since this table was read. After two intervals of
    // the cadence it was read at, as when the window stays hidden, the table is too
    // old to describe the present and the next reading only resets it.
    private var baseline: (processes: [ProcessCPUTime], date: Date, cadence: TimeInterval)?
    private var lastSample: Date?

    private static var windowVisible: Bool {
        !NSApp.isHidden && NSApp.windows.contains { window in
            window.isVisible && !window.isMiniaturized && window.canBecomeMain && window.level == .normal
        }
    }

    /// Measures every three seconds while the window is visible. With the menu bar
    /// extra on and the window closed, every ten seconds, which is enough for a glance.
    func run(samplingInBackground: @escaping @MainActor () -> Bool) async {
        let clock = ContinuousClock()
        while !Task.isCancelled {
            let nextTick = clock.now.advanced(by: .seconds(Self.visibleInterval))
            let visible = Self.windowVisible
            let backgroundDue = lastSample.map { Date().timeIntervalSince($0) >= Self.backgroundInterval } ?? true
            if visible || (backgroundDue && samplingInBackground()) {
                await recordSample(visible: visible)
            }
            do { try await clock.sleep(until: nextTick) } catch { return }
        }
    }

    private func recordSample(visible: Bool) async {
        let cadence = visible ? Self.visibleInterval : Self.backgroundInterval
        do {
            let processes = try await ProcessCPUReader.read()
            guard !Task.isCancelled else { return }
            let now = Date()
            lastSample = now
            defer { baseline = (processes, now, cadence) }
            if let baseline, now.timeIntervalSince(baseline.date) <= 2 * baseline.cadence {
                let sample = CPUSample.delta(from: baseline.processes, to: processes,
                                             over: now.timeIntervalSince(baseline.date), at: now)
                history.removeAll { now.timeIntervalSince($0.date) > Self.window }
                history.append(sample)
            } else {
                history.removeAll()
            }
            error = nil
        } catch {
            guard !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }
}
