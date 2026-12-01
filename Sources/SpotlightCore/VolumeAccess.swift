import AppKit
import Foundation

@MainActor
enum VolumeAccess {
    private struct Selection: Hashable {
        let path: String
        let uuid: String
    }
    private static var selections: [Selection: URL] = [:]

    nonisolated static func matches(_ url: URL, path: String) -> Bool {
        func normalized(_ value: URL) -> String {
            let path = value.standardizedFileURL.path
            let data = "/System/Volumes/Data"
            return path.hasPrefix(data + "/Volumes/") ? String(path.dropFirst(data.count)) : path
        }
        return url.isFileURL && normalized(url) == normalized(URL(fileURLWithPath: path))
    }

    // Keep user-selected URLs alive while mdutil or du runs, including across the
    // administrator prompt. The authorization scope applies to this selected volume.
    static func choose(_ volume: Volume) async throws -> URL {
        let selection = Selection(path: volume.path, uuid: volume.uuid ?? "")
        if let previous = selections[selection] { return previous }
        let expected = URL(fileURLWithPath: volume.path, isDirectory: true)
        let panel = NSOpenPanel()
        panel.title = "Allow access to the selected disk"
        panel.message = "Select “\(volume.name)” to allow Spotlight Be Gone to work on this disk."
        panel.prompt = "Use This Disk"
        panel.directoryURL = expected.deletingLastPathComponent()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        let validator = VolumeSelectionValidator(expectedPath: volume.path)
        panel.delegate = validator
        let response = await panel.begin()
        withExtendedLifetime(validator) {}
        guard response == .OK, let url = panel.url else { throw CancellationError() }
        try validator.panel(panel, validate: url)
        selections[selection] = url
        return url
    }
}

private final class VolumeSelectionValidator: NSObject, NSOpenSavePanelDelegate {
    let expectedPath: String
    init(expectedPath: String) { self.expectedPath = expectedPath }

    func panel(_ sender: Any, validate url: URL) throws {
        guard VolumeAccess.matches(url, path: expectedPath) else {
            throw NSError(domain: "SpotlightBeGone.VolumeAccess", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Select the disk at \(expectedPath), to grant access to the whole volume."])
        }
    }
}
