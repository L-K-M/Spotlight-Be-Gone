import AppKit
import SpotlightCore
import XCTest
@testable import SpotlightBeGone

@MainActor
final class MenuBarItemTests: XCTestCase {
    // `followSetting()` is never called here, so no item appears in the menu bar.
    func testTheMenuShowsTheReadingAndKeepsTheStandardCommands() throws {
        let menu = MenuBarItem(cpu: CPUMonitor()).menu
        XCTAssertNotNil(menu.items.first?.view)
        XCTAssertEqual(menu.items.filter { !$0.isSeparatorItem }.dropFirst().map(\.title),
                       ["Open Spotlight Be Gone", "Settings…", "Quit Spotlight Be Gone"])
        XCTAssertEqual(menu.items.first { $0.title == "Settings…" }?.keyEquivalent, ",")
        XCTAssertEqual(menu.items.last?.keyEquivalent, "q")
    }

    func testTheReadingIsSummarizedInWords() {
        let sample = CPUSample.delta(from: [], to: [
            ProcessCPUTime(pid: 1, executable: "/usr/libexec/spotlightknowledged", seconds: 0.3)
        ], over: 3)
        XCTAssertEqual(MenuBarReading.summary(sample: nil, error: nil), "Measuring Spotlight CPU…")
        XCTAssertEqual(MenuBarReading.summary(sample: nil, error: "No reading."), "No reading.")
        XCTAssertEqual(MenuBarReading.summary(sample: sample, error: nil),
                       "0 workers · \(MenuBarReading.percent(10)) with all Spotlight processes")
        XCTAssertTrue(MenuBarReading.summary(sample: sample, error: "No reading.").hasPrefix("No reading. Last sample at "))
        XCTAssertTrue(MenuBarReading.spoken(history: [sample], error: nil).hasPrefix("Spotlight Indexer \(MenuBarReading.percent(0)). "))
    }
}
