import SwiftUI
import SpotlightCore

struct VolumeView: View {
    let volume: Volume
    let request: (OperationKind) -> Void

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
                           tint: volume.store == .present ? .blue : .secondary)
            }
            ActionGroup(title: "Volume controls") {
                if volume.indexing != .enabled {
                    ActionRow(title: "Turn on indexing", detail: "Allow Spotlight to index and search this disk.", button: "Turn on…") {
                        request(.startIndexing)
                    }
                }
                if !indexingOff {
                    if volume.indexing != .enabled { Divider() }
                    ActionRow(title: "Turn off indexing", detail: "Stop updating this disk’s file index.", button: "Turn off…") {
                        request(.stopIndexing)
                    }
                }
                if volume.indexing != .searchDisabled {
                    Divider()
                    ActionRow(title: "Disable searches", detail: "Also block Spotlight searches on this disk.", button: "Disable…") {
                        request(.stopSearching)
                    }
                }
                Divider()
                ActionRow(title: "Remove index", detail: removeHint, button: "Remove…", destructive: true) {
                    request(.eraseIndex)
                }.disabled(!indexingOff || volume.store == .absent)
                Divider()
                ActionRow(title: "Rebuild index", detail: volume.indexing == .enabled
                          ? "Erase and recreate the index. This can increase CPU use."
                          : "Turn indexing on to rebuild the index.", button: "Rebuild…") {
                    request(.rebuildIndex)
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
                    Text("Index directory   \(URL(fileURLWithPath: actualPath).appendingPathComponent(".Spotlight-V100").path)")
                    if volume.store == .unknown { Text("The directory could not be checked with current permissions.") }
                    if let uuid = volume.uuid { Text("Volume ID   \(uuid)") }
                }.font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                    .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
            }
        }
    }

    private var indexingValue: String {
        switch volume.indexing {
        case .enabled: return "On"
        case .disabled: return "Off"
        case .searchDisabled: return "Off · search off"
        case .unknown: return "Unknown"
        }
    }

    private var removeHint: String {
        if volume.store == .absent { return "No index directory was found on this volume." }
        if !indexingOff { return "Turn off indexing first to remove the stored index." }
        return "Delete the stored index for this volume. Your files stay on disk."
    }
}
