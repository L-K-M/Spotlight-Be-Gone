import AppKit
import Charts
import SpotlightCore
import SwiftUI

struct CPUView: View {
    @ObservedObject var monitor: CPUMonitor
    let snapshot: Snapshot?
    let selectVolume: (Volume) -> Void
    @State private var detailFamily: CPUFamily?

    private var latest: CPUSample? { monitor.error == nil ? monitor.history.last : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PageHeader(symbol: "waveform.path.ecg", title: "CPU activity",
                       subtitle: "Track the Spotlight workers that App Tamer groups under “Spotlight Indexer”.", showsMascot: true)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    MetricCard(title: "Spotlight Indexer", value: percentage(latest?.indexerCPU),
                               symbol: "ladybug", tint: .leaf)
                    MetricCard(title: "Tracked Spotlight total", value: percentage(latest?.total),
                               symbol: "cpu", tint: .blue)
                }
                Text("Recent CPU use refreshes every 3 seconds while the window is visible. 100% equals one CPU core.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ActionGroup(title: "Indexer CPU · last minute") {
                historyChart.padding(14)
            }
            ActionGroup(title: "Process breakdown") {
                breakdown
            }
            ActionGroup(title: "Volumes with indexing enabled") {
                volumeLinks
            }
        }
    }

    @ViewBuilder
    private var historyChart: some View {
        if let newest = monitor.history.last {
            let start = newest.date.addingTimeInterval(-60)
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
                    AxisMarks(values: [start, newest.date.addingTimeInterval(-30), newest.date]) { value in
                        AxisTick()
                        AxisValueLabel(format: .dateTime.minute(.twoDigits).second(.twoDigits))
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
                    Text(error).foregroundStyle(.secondary)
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
                    Text("Count").gridColumnAlignment(.trailing)
                    Text("CPU").gridColumnAlignment(.trailing)
                }.foregroundStyle(.secondary).font(.caption)
                Divider().gridCellUnsizedAxes(.horizontal)
                ForEach(latest.families) { family in
                    GridRow {
                        Button { detailFamily = family } label: {
                            HStack(spacing: 6) {
                                Text(verbatim: family.name).lineLimit(1).truncationMode(.middle)
                                    .font(family.name == CPUSample.indexerName ? .body.weight(.semibold) : .system(.callout, design: .monospaced))
                                Image(systemName: "info.circle").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(family.name), \(family.count) processes, \(percentage(family.percent)) CPU. Show processes.")
                        Text(verbatim: String(family.count)).accessibilityHidden(true)
                        Text(verbatim: percentage(family.percent)).accessibilityHidden(true)
                    }
                    .monospacedDigit()
                }
            }.padding(14)
            .popover(item: $detailFamily) { family in
                ProcessDetailPopover(family: family, sample: latest)
            }
        } else {
            Text(latest != nil ? "No monitored Spotlight processes are running." : "Waiting for a CPU sample.")
                .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(14)
        }
    }

    @ViewBuilder
    private var volumeLinks: some View {
        let enabled = snapshot?.volumes.filter { $0.indexing == .enabled } ?? []
        if enabled.isEmpty {
            Text(snapshot == nil ? "Checking volume indexing…" : "No visible volume reports indexing enabled.")
                .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(14)
        } else {
            ForEach(enabled) { volume in
                if volume.id != enabled.first?.id { Divider() }
                Button { selectVolume(volume) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: volume.path == "/" ? "internaldrive" : "externaldrive").foregroundStyle(Color.leaf)
                        Text(verbatim: volume.name)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(14).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Manage indexing on \(volume.name)")
            }
        }
    }

    private func percentage(_ value: Double?) -> String {
        guard let value else { return "—" }
        return value.formatted(.number.precision(.fractionLength(1))) + "%"
    }

}

private struct ProcessDetailPopover: View {
    private static let maxRows = 25
    let family: CPUFamily
    let sample: CPUSample?

    private var processes: [CPUProcess] {
        Array((sample?.processes(inFamily: family.name) ?? []).prefix(Self.maxRows))
    }

    private var hiddenCount: Int {
        max(0, family.count - processes.count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: family.name).font(.headline)
                Spacer()
                Text("\(family.count) running · \(family.percent.formatted(.number.precision(.fractionLength(1))))% CPU")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            if processes.isEmpty {
                Text("No individual process IDs in the latest sample.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 5) {
                    GridRow {
                        Text("PID").frame(width: 56, alignment: .trailing)
                        Text("CPU").frame(width: 56, alignment: .trailing)
                        Text("Process").frame(maxWidth: .infinity, alignment: .leading)
                    }.foregroundStyle(.secondary).font(.caption)
                    Divider().gridCellUnsizedAxes(.horizontal)
                    ForEach(processes) { process in
                        GridRow {
                            Text(verbatim: String(process.pid)).monospacedDigit()
                                .frame(width: 56, alignment: .trailing)
                            Text(verbatim: process.percent.formatted(.number.precision(.fractionLength(1))) + "%")
                                .monospacedDigit().frame(width: 56, alignment: .trailing)
                            Text(verbatim: process.executableName).lineLimit(1).truncationMode(.middle)
                                .font(.system(.callout, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .help(process.path)
                        }.font(.callout)
                    }
                    if hiddenCount > 0 {
                        GridRow {
                            Text("")
                            Text("")
                            Text("+ \(hiddenCount) more").foregroundStyle(.secondary)
                        }.font(.caption)
                    }
                }
            }
            Divider()
            HStack {
                Spacer()
                Button {
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
                } label: {
                    Label("Open Activity Monitor", systemImage: "waveform.path.ecg")
                }
            }
        }
        .padding(18).frame(width: 380)
        .accessibilityElement(children: .contain)
    }
}

@MainActor
final class CPUMonitor: ObservableObject {
    @Published private(set) var history: [CPUSample] = []
    @Published private(set) var error: String?

    func sampleWhileWindowOpen() async {
        let clock = ContinuousClock()
        while !Task.isCancelled {
            let nextSample = clock.now.advanced(by: .seconds(3))
            let windowVisible = NSApp.windows.contains { window in
                window.isVisible && !window.isMiniaturized && window.canBecomeMain && window.level == .normal
            }
            if !NSApp.isHidden && windowVisible {
                await recordSample()
            }
            do { try await clock.sleep(until: nextSample) } catch { return }
        }
    }

    private func recordSample() async {
        do {
            let sample = try await CPUSample.read()
            guard !Task.isCancelled else { return }
            if let previous = history.last, sample.date.timeIntervalSince(previous.date) > 6 || sample.date <= previous.date {
                history.removeAll()
            }
            history.removeAll { sample.date.timeIntervalSince($0.date) > 60 }
            history.append(sample)
            error = nil
        } catch {
            guard !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }
}
