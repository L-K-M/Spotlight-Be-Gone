import XCTest
@testable import SpotlightCore

final class StatusTests: XCTestCase {
    func testPerVolumePolicyRecognizesCompleteStatusLines() {
        let path = "/System/Volumes/Data/Volumes/Drive with spaces:\n\t"
        XCTAssertEqual(StatusProbe.indexingStatus(code: 0, output: path + "Indexing enabled. \n").state, .enabled)
        XCTAssertEqual(StatusProbe.indexingStatus(code: 0, output: path + "Indexing disabled.").state, .disabled)
        XCTAssertEqual(StatusProbe.indexingStatus(code: 0, output: path + "Indexing and searching disabled.").state, .searchDisabled)
        XCTAssertEqual(StatusProbe.indexingStatus(code: 0, output: "Spotlight server is disabled.").state, .unknown)
        XCTAssertEqual(StatusProbe.indexingStatus(code: 0, output: "Error: unknown indexing state.").state, .unknown)
        XCTAssertEqual(StatusProbe.indexingStatus(code: 0, output: "Must be root to run this command").state, .unknown)
        XCTAssertEqual(StatusProbe.indexingStatus(code: 1, output: path + "Indexing enabled.").state, .unknown)
    }

    func testServiceRuntimeUsesTheTopLevelProperties() {
        let output = """
        system/com.apple.metadata.mds = {
            state = running
            pid = 410
            nested = {
                state = inactive
                pid = 998
            }
        }
        """
        let running = StatusProbe.serviceRuntime(code: 0, output: output)
        XCTAssertEqual(running.state, "Running")
        XCTAssertEqual(running.pid, 410)
        XCTAssertEqual(StatusProbe.serviceRuntime(code: 0, output: output.replacingOccurrences(of: "state = running", with: "state = waiting")).state, "Loaded")
        XCTAssertEqual(StatusProbe.serviceRuntime(code: 113, output: "Could not find service \"com.apple.metadata.mds\" in domain for system").state, "Unloaded")
        XCTAssertEqual(StatusProbe.serviceRuntime(code: 1, output: "Operation not permitted").state, "Unknown")
        XCTAssertEqual(StatusProbe.serviceRuntime(code: 0, output: "").state, "Unknown")
    }

    func testOverrideDistinguishesDefaultFromAnUnreadableList() {
        func overrideWith(_ line: String) -> String {
            StatusProbe.serviceOverride(code: 0, output: "disabled services = {\n\t\(line)\n}").state
        }
        XCTAssertEqual(overrideWith("\"com.apple.metadata.mds\" => disabled"), "Disabled")
        XCTAssertEqual(overrideWith("\"com.apple.metadata.mds\" => false"), "Enabled")
        XCTAssertEqual(overrideWith("\"com.apple.metadata.mds.index\" => disabled"), "System default")
        XCTAssertEqual(overrideWith("\"com.apple.metadata.mds\" => undecodable"), "Unknown")
        XCTAssertEqual(StatusProbe.serviceOverride(code: 0, output: "disabled services = {\n").state, "Unknown")
        XCTAssertEqual(StatusProbe.serviceOverride(code: 5, output: "").state, "Unknown")
    }

    func testCustomSIPAndFailedChecksStayDistinct() {
        XCTAssertEqual(StatusProbe.sipState(code: 0, output: "System Integrity Protection status: enabled."), "Enabled")
        XCTAssertEqual(StatusProbe.sipState(code: 0, output: "System Integrity Protection status: disabled."), "Disabled")
        XCTAssertEqual(StatusProbe.sipState(code: 0, output: "System Integrity Protection status: unknown (Custom Configuration).\nDebugging Restrictions: disabled"), "Custom")
        XCTAssertEqual(StatusProbe.sipState(code: 1, output: "System Integrity Protection status: disabled."), "Unknown")
    }

    func testMissingMountCannotBeReportedAsAnAbsentIndex() {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        XCTAssertEqual(StatusProbe.storeState(volumePath: path), .unknown)
        XCTAssertEqual(StatusProbe.storeState(volumePath: "/private/tmp"), .unknown)
    }
}
