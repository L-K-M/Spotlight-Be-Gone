import AppKit
import Combine
import SpotlightCore
import SwiftUI

/// The opt-in menu bar item: the latest reading, and a menu with its history that opens
/// the window. Changes keep their confirmation flow in the app.
///
/// SwiftUI's `MenuBarExtra` shrinks every picture in a menu to icon size, so this is an
/// AppKit item, whose menu can hold a view.
@MainActor
final class MenuBarItem: NSObject, NSMenuDelegate {
    let menu = NSMenu()
    private let cpu: CPUMonitor
    private let readingItem = NSMenuItem()
    private let readingView: NSHostingView<MenuBarReading>
    private var statusItem: NSStatusItem?
    private var removal: NSKeyValueObservation?
    private var subscriptions: Set<AnyCancellable> = []

    init(cpu: CPUMonitor) {
        self.cpu = cpu
        readingView = NSHostingView(rootView: MenuBarReading(cpu: cpu))
        super.init()

        readingItem.view = readingView
        menu.delegate = self
        menu.items = [
            readingItem,
            .separator(),
            item("Open Spotlight Be Gone", #selector(openMainWindow)),
            item("Settings…", #selector(openSettings), key: ","),
            .separator(),
            item("Quit Spotlight Be Gone", #selector(quit), key: "q")
        ]
    }

    /// Shows the item while the setting is on. Call once, after launch.
    func followSetting() {
        // The main queue also runs while a menu is open, unlike the default run loop mode.
        UserDefaults.standard.publisher(for: \.menuBarExtra)
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] shown in MainActor.assumeIsolated { shown ? self?.show() : self?.hide() } }
            .store(in: &subscriptions)
        cpu.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in MainActor.assumeIsolated { self?.updateReading() } }
            .store(in: &subscriptions)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        resizeReading()
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func show() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.menu = menu
        item.behavior = .removalAllowed
        item.isVisible = true
        statusItem = item
        // Dragging the item out of the menu bar turns the setting off.
        removal = item.observe(\.isVisible, options: [.new]) { _, change in
            guard change.newValue == false else { return }
            Task { @MainActor in
                UserDefaults.standard.menuBarExtra = false
                // Without the item, the app must not keep running with no window at all.
                EnvironmentValues().openWindow(id: "main")
            }
        }
        updateReading()
    }

    private func hide() {
        guard let item = statusItem else { return }
        removal = nil
        statusItem = nil
        NSStatusBar.system.removeStatusItem(item)
    }

    private func updateReading() {
        guard let button = statusItem?.button else { return }
        if cpu.error == nil, let sample = cpu.history.last {
            let percent = MenuBarReading.percent(sample.indexerCPU)
            button.image = nil
            button.title = percent
            button.setAccessibilityLabel("Spotlight Be Gone, Spotlight Indexer \(percent) CPU")
        } else {
            button.title = ""
            button.image = NSImage(systemSymbolName: "waveform.path.ecg", accessibilityDescription: nil)
            button.setAccessibilityLabel(cpu.error.map { "Spotlight Be Gone, \($0)" } ?? "Spotlight Be Gone")
        }
        readingItem.setAccessibilityLabel(MenuBarReading.spoken(history: cpu.history, error: cpu.error))
        resizeReading()
    }

    private func resizeReading() {
        let size = readingView.fittingSize
        if readingView.frame.size != size { readingView.setFrameSize(size) }
    }

    @objc private func openMainWindow() {
        EnvironmentValues().openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func openSettings() {
        EnvironmentValues().openSettings()
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

/// Off by default: turning it on keeps the app running after its window closes.
enum MenuBarExtraSetting {
    static let key = "menuBarExtra"
    static let defaultValue = false

    static var isEnabled: Bool { UserDefaults.standard.menuBarExtra }
}

extension UserDefaults {
    // Key-value observing works only if the property is named like `MenuBarExtraSetting.key`.
    @objc fileprivate(set) dynamic var menuBarExtra: Bool {
        get { bool(forKey: MenuBarExtraSetting.key) }
        set { set(newValue, forKey: MenuBarExtraSetting.key) }
    }
}
