import SwiftUI
import SpotlightCore

struct VolumeView: View {
    let volume: Volume
    let rule: RememberedDrive?
    // Owned by ContentView, so a measurement outlives this page.
    @ObservedObject var sizes: IndexSizeCache
    let remember: () -> Void
    let manageRules: () -> Void
    let openService: () -> Void
    let request: (OperationKind, IndexSizeReading?) -> Void

    private var currentSize: IndexSizeReading? { sizes.reading(for: volume) }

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
                    if let settings = URL(string: "x-apple.systempreferences:com.apple.Spotlight-Settings.extension") {
                        Link("Open Spotlight settings…", destination: settings).font(.caption)
                    }
                }.font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                    .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
            }
        }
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
        let measuring = sizes.isMeasuring(volume)
        return HStack(spacing: 12) {
            Image(systemName: "internaldrive").foregroundStyle(.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text("Index size on disk").foregroundStyle(.secondary)
                    Text(currentSize?.displayText ?? (measuring ? "Measuring…" : "Not measured"))
                        .fontWeight(.semibold).monospacedDigit()
                }
                if let currentSize {
                    Text(currentSize.detail).font(.caption).foregroundStyle(.secondary)
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            if measuring {
                ProgressView().controlSize(.small).accessibilityLabel("Measuring index size")
            } else if volume.store != .absent {
                measureButtons
            }
        }
        .font(.callout)
        .padding(.horizontal, 16).padding(.bottom, 12)
    }

    @ViewBuilder
    private var measureButtons: some View {
        if currentSize == .needsAccess {
            Button("Measure as administrator…") { Task { await sizes.measure(volume, as: .administrator) } }
        } else if currentSize == .privacyRestricted,
                  let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            Link("Open Full Disk Access…", destination: settings)
        }
        if currentSize == nil {
            Button("Measure") { Task { await sizes.measure(volume) } }
                .accessibilityHint("Reads how much space the index of this disk uses.")
        } else {
            Button { Task { await sizes.measure(volume) } } label: { Image(systemName: "arrow.clockwise") }
                .help("Refresh index size").accessibilityLabel("Refresh index size")
        }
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
