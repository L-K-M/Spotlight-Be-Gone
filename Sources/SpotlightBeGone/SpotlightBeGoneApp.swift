import AppKit
import SwiftUI

@main
struct SpotlightBeGoneApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @AppStorage(MenuBarExtraSetting.key) private var menuBarExtra = MenuBarExtraSetting.defaultValue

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

        MenuBarExtra(isInserted: $menuBarExtra) {
            MenuBarContent(cpu: delegate.cpu)
        } label: {
            MenuBarLabel(cpu: delegate.cpu)
        }
        .menuBarExtraStyle(.menu)

        Settings { SettingsView() }
    }
}

/// Off by default: turning it on keeps the app running after its window closes.
enum MenuBarExtraSetting {
    static let key = "menuBarExtra"
    static let defaultValue = false

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: key) }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let cpu = CPUMonitor()

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { await cpu.run(samplingInBackground: { MenuBarExtraSetting.isEnabled }) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !MenuBarExtraSetting.isEnabled
    }
}
