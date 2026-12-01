import AppKit
import SwiftUI

@main
struct SpotlightBeGoneApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    var body: some Scene {
        Window("Spotlight Be Gone", id: "main") {
            ContentView().frame(minWidth: 840, minHeight: 550)
        }
        .defaultSize(width: 1020, height: 720)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands { CommandGroup(replacing: .newItem) { } }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
