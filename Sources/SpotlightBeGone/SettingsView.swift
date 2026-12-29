import SwiftUI

struct SettingsView: View {
    @AppStorage(MenuBarExtraSetting.key) private var menuBarExtra = MenuBarExtraSetting.defaultValue
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Form {
            Toggle("Show Spotlight CPU in the menu bar", isOn: $menuBarExtra)
            Text("While shown, Spotlight Be Gone keeps running after its window is closed and measures Spotlight every ten seconds in the background. Quit from the menu bar item or with ⌘Q. With the window open it measures every three seconds.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .formStyle(.grouped)
        .frame(width: 460)
        // Turning the item off must not leave the app running with no window at all.
        .onChange(of: menuBarExtra) { _, shown in
            if !shown { openWindow(id: "main") }
        }
    }
}
