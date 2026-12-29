import AppKit
import SwiftUI

@main
struct SpotlightBeGoneApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    var body: some Scene {
        Window("Spotlight Be Gone", id: "main") {
            ContentView(cpu: delegate.cpu)
        }
        .defaultSize(width: 1020, height: 720)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) { }
            CommandGroup(replacing: .help) {
                Link("Spotlight Be Gone Help", destination: URL(string: "https://github.com/L-K-M/Spotlight-Be-Gone#readme")!)
            }
        }

        Settings { SettingsView() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let cpu = CPUMonitor()
    private lazy var menuBarItem = MenuBarItem(cpu: cpu)

    func applicationDidFinishLaunching(_ notification: Notification) {
        menuBarItem.followSetting()
        Task { await cpu.run(samplingInBackground: { MenuBarExtraSetting.isEnabled }) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !MenuBarExtraSetting.isEnabled
    }
}
