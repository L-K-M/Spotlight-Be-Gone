import SpotlightCore
import SwiftUI

struct ServiceView: View {
    let service: ServiceInfo
    // The same live samples as the CPU page, so both pages agree.
    @ObservedObject var monitor: CPUMonitor
    let unloadBlockedBySIP: Bool
    let request: (OperationKind) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            PageHeader(
                symbol: "gearshape.2",
                title: "System service",
                subtitle: "The Spotlight metadata service manages indexes across volumes."
            )

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    MetricCard(
                        title: "Service status",
                        value: service.runtime,
                        symbol: "waveform.path.ecg",
                        tint: service.runtime == "Running" ? .teal : .secondary
                    )
                    MetricCard(
                        title: "Launch policy",
                        value: service.override,
                        symbol: "power",
                        tint: service.override == "Disabled" ? .orange : .secondary
                    )
                }
                Label(workerActivity, systemImage: "cpu")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            ActionGroup(title: "Service controls") {
                registrationAction
                Divider()
                policyAction
            }

            VStack(alignment: .leading, spacing: 8) {
                Label("System Integrity Protection · \(service.sip)", systemImage: "lock.shield")
                    .font(.headline)
                Text(unloadBlockedBySIP
                     ? "To stop indexing a disk, select it under Volumes and choose Turn off indexing."
                     : "macOS can decline changes to this Apple service, even with administrator approval.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            DisclosureGroup("Service details") {
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: "system/com.apple.metadata.mds")
                    if let pid = service.pid {
                        Text(verbatim: "Process ID  \(pid)")
                    }
                    if !service.detail.isEmpty {
                        Text(verbatim: service.detail)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .padding(.top, 6)
            }
        }
    }

    private var workerActivity: String {
        guard monitor.error == nil else { return "Worker activity unavailable" }
        guard let sample = monitor.history.last else { return "Measuring worker activity…" }
        let count = sample.indexerCount
        let workers = count == 1 ? "1 metadata worker" : "\(count) metadata workers"
        let percent = sample.indexerCPU.formatted(.number.precision(.fractionLength(1)))
        return "\(workers) across all volumes · \(percent)% CPU"
    }

    @ViewBuilder
    private var registrationAction: some View {
        switch service.runtime {
        case "Running", "Loaded":
            ActionRow(
                title: "Unload service",
                detail: unloadBlockedBySIP
                    ? "System Integrity Protection blocked unloading this service on this Mac."
                    : "Remove the metadata service from launchd for this session.",
                button: "Unload…",
                destructive: true
            ) { request(.unloadService) }
            .disabled(unloadBlockedBySIP)
        case "Unloaded":
            let blocked = service.override == "Disabled"
            ActionRow(
                title: "Load service",
                detail: blocked
                    ? "Enable the launch policy first so macOS can load the service."
                    : "Register the metadata service with launchd for this session.",
                button: "Load…"
            ) { request(.loadService) }
            .disabled(blocked)
        default:
            ActionRow(
                title: "Service registration",
                detail: "Refresh to check whether the service is loaded.",
                button: "Unload…",
                destructive: true
            ) { request(.unloadService) }
            .disabled(true)
        }
    }

    @ViewBuilder
    private var policyAction: some View {
        switch service.override {
        case "Disabled":
            ActionRow(
                title: "Enable launch policy",
                detail: "Allow macOS to load this service, including after a restart.",
                button: "Enable…"
            ) { request(.enableService) }
        case "Enabled", "System default":
            ActionRow(
                title: "Disable launch policy",
                detail: "Prevent future loads, including after a restart. A running service continues until unloaded.",
                button: "Disable…",
                destructive: true
            ) { request(.disableService) }
        default:
            ActionRow(
                title: "Launch policy",
                detail: "Refresh to check the current launch policy.",
                button: "Disable…",
                destructive: true
            ) { request(.disableService) }
            .disabled(true)
        }
    }
}
