import AppKit
import SwiftUI

@main
struct SpotlightBeGoneApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    // Shared between the window and the menu bar extra, so closing the window
    // keeps the live reading, the status and the action log in one place.
    @StateObject private var model = AppModel()
    @StateObject private var cpu = CPUMonitor()

    var body: some Scene {
        Window("Spotlight Be Gone", id: "main") {
            ContentView(model: model, cpu: cpu).frame(minWidth: 840, minHeight: 550)
        }
        .defaultSize(width: 1020, height: 720)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands { CommandGroup(replacing: .newItem) { } }
        MenuBarExtra(isInserted: .constant(true)) {
            MenuBarContent(monitor: cpu, model: model)
        } label: {
            HStack(spacing: 3) {
                Text(menuTitle)
                Image(systemName: menuSymbol)
            }
        }
        .menuBarExtraStyle(.window)
    }

    private var menuTitle: String {
        guard let latest = cpu.history.last else { return "—" }
        return latest.indexerCPU.formatted(.number.precision(.fractionLength(0))) + "%"
    }

    private var menuSymbol: String {
        guard let latest = cpu.history.last else { return "leaf" }
        if latest.indexerCPU >= 100 { return "ladybug.fill" }
        if latest.indexerCPU >= 25 { return "ladybug" }
        return "leaf"
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    // The menu bar extra keeps the app alive after the window closes.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { NotificationCenter.default.post(name: .openMainWindow, object: nil) }
        sender.activate(ignoringOtherApps: true)
        return true
    }
}
