import AppKit
import SpotlightCore
import SwiftUI

/// The processes behind one row of the CPU page's breakdown.
struct ProcessList: View {
    private static let limit = 25
    let family: CPUFamily
    let sampled: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(verbatim: family.name)
                    Spacer()
                    Text(percentage(family.percent)).monospacedDigit()
                }.font(.headline)
                if let sampled {
                    Text("\(family.count == 1 ? "1 process" : "\(family.count) processes") in the sample at \(sampled.formatted(date: .omitted, time: .standard))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Divider()
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 5) {
                GridRow {
                    Text("Process").frame(maxWidth: .infinity, alignment: .leading)
                    Text("PID").gridColumnAlignment(.trailing)
                    Text("CPU").gridColumnAlignment(.trailing)
                }.foregroundStyle(.secondary).font(.caption)
                ForEach(family.processes.prefix(Self.limit)) { process in
                    GridRow {
                        Text(verbatim: process.name).font(.system(.callout, design: .monospaced))
                            .lineLimit(1).truncationMode(.middle).help(process.executable)
                        Text(verbatim: String(process.pid)).foregroundStyle(.secondary)
                        Text(percentage(process.percent))
                    }
                    .font(.callout).monospacedDigit()
                    .accessibilityElement(children: .combine)
                }
            }
            if family.count > Self.limit {
                Text("And \(family.count - Self.limit) more that used less CPU.").font(.caption).foregroundStyle(.secondary)
            }
            if let activityMonitor = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") {
                Divider()
                Button("Open Activity Monitor") {
                    NSWorkspace.shared.openApplication(at: activityMonitor, configuration: .init())
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(18).frame(width: 340)
    }

    private func percentage(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1))) + "%"
    }
}
