import AppKit
import Charts
import SpotlightCore
import SwiftUI

struct CPUView: View {
    @ObservedObject var monitor: CPUMonitor
    let snapshot: Snapshot?
    /// A change is running, so another cannot start.
    let busy: Bool
    let turnOff: ([Volume]) -> Void
    let selectVolume: (Volume) -> Void
    /// The family whose processes are listed in a popover.
    @State private var listedFamily: String?

    private var latest: CPUSample? { monitor.history.last }
    // After a failed reading the last good one stays, marked as old.
    private var stale: Bool { monitor.error != nil }
    private var pestLevel: PestLevel? {
        guard !stale, let latest else { return nil }
        return PestLevel(indexerCPU: latest.indexerCPU, volumes: snapshot?.volumes)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PageHeader(symbol: "waveform.path.ecg", title: "CPU activity",
                       subtitle: "See how much CPU Spotlight’s indexing workers and related processes are using.",
                       showsMascot: true, pestLevel: pestLevel)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    MetricCard(title: "Spotlight Indexer", value: percentage(latest?.indexerCPU),
                               symbol: "ladybug", tint: .leaf, stale: stale)
                    MetricCard(title: "Tracked Spotlight total", value: percentage(latest?.total),
                               symbol: "cpu", tint: .ochre, stale: stale)
                }
                if let error = monitor.error, let latest {
                    Label {
                        Text("\(error) The figures are from the last sample, taken at \(time(of: latest)).")
                    } icon: {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                    .font(.callout)
                }
                volumeChips
                Text("Recent CPU use refreshes every 3 seconds while the window is visible. 100% equals one CPU core.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ActionGroup(title: "Indexer CPU · last minute") {
                historyChart.padding(14)
            }
            ActionGroup(title: "Process breakdown") {
                breakdown.opacity(stale ? 0.65 : 1)
            }
        }
    }

    @ViewBuilder
    private var historyChart: some View {
        // The monitor keeps more than the last minute, for the menu bar item.
        let samples = CPUHistory.samples(monitor.history, within: 60)
        if let newest = samples.last {
            // Grow the window with the first minute of history so a fresh chart is not mostly empty.
            let span = max(6, min(60, newest.date.timeIntervalSince(samples.first?.date ?? newest.date)))
            let start = newest.date.addingTimeInterval(-span)
            let ceiling = IndexerMarks.ceiling(for: samples)
            VStack(alignment: .leading, spacing: 8) {
                Chart { IndexerMarks(samples: samples) }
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

                // The axis labels the newest sample "now" or "last". Its time tells how old it is.
                Text(stale ? "The chart ends at the last sample, taken at \(time(of: newest))."
                           : "Latest sample at \(time(of: newest))")
                    .foregroundStyle(.secondary)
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
                        familyButton(family)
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

    private func familyButton(_ family: CPUFamily) -> some View {
        Button { listedFamily = family.name } label: {
            HStack(spacing: 6) {
                Text(verbatim: family.name).lineLimit(1).truncationMode(.middle)
                    .font(family.name == CPUSample.indexerName ? .body.weight(.semibold) : .system(.callout, design: .monospaced))
                Image(systemName: "info.circle").font(.caption).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Show the processes in \(family.name)")
        .accessibilityLabel("\(family.name), \(family.count) processes, \(percentage(family.percent)) CPU")
        .accessibilityHint("Shows the processes.")
        .popover(isPresented: Binding(get: { listedFamily == family.name },
                                      set: { if !$0 { listedFamily = nil } })) {
            // The row passes the newest sample, so an open list keeps up with it.
            ProcessList(family: family, sampled: latest?.date)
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
            let disks = AppModel.disksToTurnOff(in: snapshot)
            if disks.count > 1 {
                Button("Turn off indexing on \(disks.count) disks…") { turnOff(disks) }
                    .controlSize(.small).disabled(busy)
            }
        }
    }

    // Ages instead of clock times: a minute:second tick such as "24:00" reads as a time of day.
    private func ageLabel(_ secondsAgo: TimeInterval) -> String {
        let seconds = Int(secondsAgo.rounded())
        return seconds == 0 ? (stale ? "last" : "now") : "\u{2212}\(seconds) s"
    }

    private func time(of sample: CPUSample) -> String {
        sample.date.formatted(date: .omitted, time: .standard)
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
    /// The menu bar item shows this much; the CPU page shows the last minute of it.
    static let window: TimeInterval = 600

    @Published private(set) var history: [CPUSample] = []
    @Published private(set) var error: String?
    private var recent = CPUHistory(window: CPUMonitor.window)
    private var lastSample: ContinuousClock.Instant?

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
            let backgroundDue = lastSample.map { clock.now - $0 >= .seconds(Self.backgroundInterval) } ?? true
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
            let moment = CPUHistory.Moment()
            lastSample = moment.instant
            recent.record(processes, at: moment, cadence: cadence)
            history = recent.samples
            error = nil
        } catch {
            guard !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }
}
