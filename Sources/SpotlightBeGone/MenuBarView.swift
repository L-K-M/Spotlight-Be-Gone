import AppKit
import Charts
import SpotlightCore
import SwiftUI

extension Notification.Name {
    static let openMainWindow = Notification.Name("ch.lkmc.SpotlightBeGone.openMainWindow")
}

/// The menu bar extra: a live indexer reading with a mini history, plus quick
/// actions. Its content stays alive while the app runs, so it can reopen the
/// main window even after the window was closed.
struct MenuBarContent: View {
    @ObservedObject var monitor: CPUMonitor
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    private var latest: CPUSample? { monitor.history.last }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 20, height: 20)
                    .accessibilityHidden(true)
                Text("Spotlight Be Gone").font(.headline)
                Spacer()
                Text(percentage(latest?.indexerCPU)).font(.title3.weight(.bold)).monospacedDigit()
                    .accessibilityLabel("Spotlight Indexer CPU")
            }
            miniChart
            if let latest {
                Text("Indexer \(percentage(latest.indexerCPU)) across \(latest.indexerCount) workers · tracked total \(percentage(latest.total))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let error = monitor.error {
                Text(error).font(.caption).foregroundStyle(.orange)
            }
            Divider()
            Button("Open Spotlight Be Gone") { openMainWindow() }
            Button("Refresh status now") { Task { await model.refresh() } }
                .disabled(model.refreshing || model.running != nil || model.ruleBusy)
            Divider()
            Button("Quit Spotlight Be Gone") { NSApp.terminate(nil) }.keyboardShortcut("q")
        }
        .padding(12).frame(width: 260)
        .onReceive(NotificationCenter.default.publisher(for: .openMainWindow)) { _ in openMainWindow() }
    }

    private func openMainWindow() {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }

    private var miniChart: some View {
        Group {
            if let newest = monitor.history.last, monitor.history.count > 1 {
                let start = newest.date.addingTimeInterval(-60)
                let peak = monitor.history.map(\.indexerCPU).max() ?? 0
                let ceiling = [25.0, 50, 100, 200, 400].first(where: { $0 >= peak }) ?? (ceil(peak / 100) * 100)
                Chart(monitor.history) { sample in
                    AreaMark(x: .value("Time", sample.date), y: .value("Indexer CPU", sample.indexerCPU))
                        .foregroundStyle(LinearGradient(colors: [.leaf.opacity(0.30), .leaf.opacity(0.02)],
                                                        startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Time", sample.date), y: .value("Indexer CPU", sample.indexerCPU))
                        .foregroundStyle(Color.leaf).lineStyle(StrokeStyle(lineWidth: 1.5))
                }
                .chartXScale(domain: start...newest.date)
                .chartYScale(domain: 0...max(25, ceiling))
                .chartXAxis(.hidden)
                .chartYAxis {
                    AxisMarks(position: .leading, values: [0, max(25, ceiling)]) { value in
                        if let y = value.as(Double.self) {
                            AxisValueLabel { Text("\(y.formatted())%").font(.caption2) }
                        }
                    }
                }
                .frame(height: 56)
                .accessibilityLabel("Spotlight Indexer CPU history, last minute")
            } else {
                Text(monitor.history.isEmpty ? "Measuring CPU activity…" : "Waiting for more samples.")
                    .font(.caption).foregroundStyle(.secondary).frame(height: 56)
            }
        }
    }

    private func percentage(_ value: Double?) -> String {
        guard let value else { return "—" }
        return value.formatted(.number.precision(.fractionLength(0))) + "%"
    }
}
