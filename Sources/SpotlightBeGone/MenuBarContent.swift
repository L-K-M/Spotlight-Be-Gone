import AppKit
import SpotlightCore
import SwiftUI

/// The menu bar shows the latest reading and opens the window; changes keep
/// their confirmation flow in the app.
struct MenuBarLabel: View {
    @ObservedObject var cpu: CPUMonitor

    var body: some View {
        if let percent = latestPercent {
            Text(verbatim: percent + "%")
                .accessibilityLabel("Spotlight Be Gone, Spotlight Indexer \(percent)% CPU")
        } else {
            Image(systemName: "waveform.path.ecg")
                .accessibilityLabel(cpu.error.map { "Spotlight Be Gone, \($0)" } ?? "Spotlight Be Gone")
        }
    }

    private var latestPercent: String? {
        guard cpu.error == nil, let sample = cpu.history.last else { return nil }
        return sample.indexerCPU.formatted(.number.precision(.fractionLength(1)))
    }
}

struct MenuBarContent: View {
    @ObservedObject var cpu: CPUMonitor
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let sample = cpu.history.last, cpu.error == nil {
            Text("Spotlight Indexer · \(percent(sample.indexerCPU)) · \(workers(sample.indexerCount))")
            Text("All tracked processes · \(percent(sample.total))")
            Text("Sampled \(sample.date.formatted(date: .omitted, time: .shortened))")
        } else {
            Text(cpu.error ?? "Measuring Spotlight CPU…")
        }
        Divider()
        Button("Open Spotlight Be Gone") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        SettingsLink { Text("Settings…") }
        Divider()
        Button("Quit Spotlight Be Gone") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private func percent(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1))) + "%"
    }

    private func workers(_ count: Int) -> String {
        count == 1 ? "1 worker" : "\(count) workers"
    }
}

struct SettingsView: View {
    @AppStorage(MenuBarExtraSetting.key) private var menuBarExtra = MenuBarExtraSetting.defaultValue
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Form {
            Toggle("Show Spotlight CPU in the menu bar", isOn: $menuBarExtra)
            Text("While shown, Spotlight Be Gone keeps running after its window is closed and measures Spotlight every ten seconds in the background. Quit from the menu bar item or with ⌘Q. With the window open it measures every three seconds.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .formStyle(.grouped)
        .frame(width: 460)
        // Turning the item off must not leave the app running with no window at all.
        .onChange(of: menuBarExtra) { _, shown in
            if !shown { openWindow(id: "main") }
        }
    }
}
