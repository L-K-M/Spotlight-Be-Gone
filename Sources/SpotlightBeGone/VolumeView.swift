import SwiftUI
import SpotlightCore

struct VolumeView: View {
    let volume: Volume
    let rule: RememberedDrive?
    let remember: () -> Void
    let manageRules: () -> Void
    let openService: () -> Void
    let request: (OperationKind, IndexSizeReading?) -> Void

    private struct SizeTarget: Hashable {
        let path: String
        let uuid: String?
        let store: StoreState
    }

    @State private var size: IndexSizeReading?
    @State private var measuredTarget: SizeTarget?
    @State private var measurementID = UUID()

    private var target: SizeTarget { SizeTarget(path: volume.path, uuid: volume.uuid, store: volume.store) }
    private var currentSize: IndexSizeReading? { measuredTarget == target ? size : nil }

    private var indexingOff: Bool { [.disabled, .searchDisabled].contains(volume.indexing) }
    private var actualPath: String { spotlightMount(for: volume.path) }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            PageHeader(symbol: volume.path == "/" ? "internaldrive" : "externaldrive",
                       title: volume.name, subtitle: volume.path == "/" ? "Startup disk · \(actualPath)" : volume.path)
            HStack(spacing: 12) {
                MetricCard(title: "File indexing", value: indexingValue, symbol: "magnifyingglass",
                           tint: volume.indexing == .enabled ? .leaf : .secondary)
                MetricCard(title: "Index directory", value: volume.store.rawValue, symbol: "folder",
                           tint: volume.store == .present ? .ochre : .secondary)
            }
            ActionGroup(title: "Volume controls") {
                if volume.indexing == .serverOff {
                    ActionRow(title: "Spotlight service is off",
                              detail: "macOS reports no indexing policy while the metadata service is unloaded. Load it in System service, then refresh.",
                              button: "Open service") { openService() }
                } else {
                    policyRows
                }
                Divider()
                ActionRow(title: "Remove index", detail: removeHint, button: "Remove…", destructive: true) {
                    request(.eraseIndex, currentSize)
                }.disabled(!indexingOff || volume.store == .absent)
                indexSizeRow
                Divider()
                ActionRow(title: "Rebuild index", detail: rebuildHint, button: "Rebuild…", destructive: true) {
                    request(.rebuildIndex, nil)
                }.disabled(volume.indexing != .enabled)
            }
            .disabled(volume.uuid == nil)
            if volume.uuid == nil {
                Label("macOS did not supply a volume identifier. Changes require a verified target.", systemImage: "info.circle")
                    .font(.callout).foregroundStyle(.secondary)
            }
            DisclosureGroup("Volume details") {
                VStack(alignment: .leading, spacing: 6) {
                    Text(volume.indexingDetail)
                    ForEach(spotlightIndexPaths(for: volume.path), id: \.self) { path in
                        Text("Index directory   \(path)")
                    }
                    if volume.store == .unknown { Text("The directory could not be checked with current permissions.") }
                    if let uuid = volume.uuid { Text("Volume ID   \(uuid)") }
                }.font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                    .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
            }
        }
        .task(id: target) { await measureSize(authorized: false) }
    }

    @ViewBuilder
    private var policyRows: some View {
        if volume.indexing != .enabled || rule != nil {
            ActionRow(title: "Turn on indexing", detail: rule == nil
                      ? "Allow Spotlight to index and search this disk."
                      : "Remove the saved rule and allow Spotlight to index this disk.", button: "Turn on…") {
                request(.startIndexing, nil)
            }
        }
        if !indexingOff {
            if volume.indexing != .enabled || rule != nil { Divider() }
            ActionRow(title: "Turn off indexing", detail: "Stop updating this disk’s file index.", button: "Turn off…") {
                request(.stopIndexing, nil)
            }
        }
        if let rule {
            Divider()
            ActionRow(title: "Remembered drive", detail: rule.ruleStatus, button: "Manage rule") {
                manageRules()
            }
        } else if indexingOff && IndexingRules.canRemember(volume) {
            Divider()
            ActionRow(title: "Keep indexing off", detail: "Reapply this setting after a restart or reconnect.",
                      button: "Keep off…", action: remember)
        }
        if volume.indexing != .searchDisabled {
            Divider()
            ActionRow(title: "Disable searches", detail: "Also block Spotlight searches on this disk.", button: "Disable…") {
                request(.stopSearching, nil)
            }
        }
    }

    private var indexSizeRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "internaldrive").foregroundStyle(.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text("Index size on disk").foregroundStyle(.secondary)
                    Text(currentSize?.displayText ?? "Measuring…").fontWeight(.semibold).monospacedDigit()
                }
                if let currentSize {
                    Text(currentSize.detail).font(.caption).foregroundStyle(.secondary)
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            if currentSize == .needsAccess {
                Button("Measure as administrator…") { Task { await measureSize(authorized: true) } }
            } else if currentSize == .privacyRestricted,
                      let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                Link("Open Full Disk Access…", destination: settings)
            }
            Button { Task { await measureSize(authorized: false) } } label: {
                Image(systemName: "arrow.clockwise")
            }
            .help("Refresh index size").accessibilityLabel("Refresh index size")
            .disabled(currentSize == nil)
        }
        .font(.callout)
        .padding(.horizontal, 16).padding(.bottom, 12)
    }

    @MainActor
    private func measureSize(authorized: Bool) async {
        let id = UUID()
        let selected = target
        measurementID = id
        size = nil
        let result = await IndexSizeProbe.measure(volume, authorized: authorized)
        guard !Task.isCancelled, measurementID == id else { return }
        measuredTarget = selected
        size = result
    }

    private var indexingValue: String {
        switch volume.indexing {
        case .enabled: return "On"
        case .disabled: return "Off"
        case .searchDisabled: return "Off · search off"
        case .serverOff: return "Service off"
        case .unknown: return "Unknown"
        }
    }

    private var removeHint: String {
        if volume.store == .absent { return "No index directory was found on this volume." }
        if volume.indexing == .serverOff { return "Load the Spotlight service before removing the stored index." }
        if !indexingOff { return "Turn off indexing first to remove the stored index." }
        return "Delete the stored index for this volume. Your files stay on disk."
    }

    private var rebuildHint: String {
        if volume.indexing == .serverOff { return "Load the Spotlight service to rebuild the index." }
        return volume.indexing == .enabled
            ? "Erase and recreate the index. This can increase CPU use."
            : "Turn indexing on to rebuild the index."
    }
}
