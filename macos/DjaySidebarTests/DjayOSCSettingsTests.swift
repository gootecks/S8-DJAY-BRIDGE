@testable import DjaySidebar
import XCTest

@MainActor
final class DjayOSCSettingsTests: XCTestCase {
    private let toggle = FakeNode("AXCheckBox", strings: ["AXValue": "1", "AXEnabled": "1"])

    private func sender(host: String = "127.0.0.1", port: String = "10000") -> FakeNode {
        FakeNode("AXGroup", children: [
            FakeNode("AXStaticText", strings: ["AXValue": "Enable OSC"]), toggle,
            FakeNode("AXTextField", strings: ["AXValue": host]),
            FakeNode("AXTextField", strings: ["AXValue": port]),
            FakeNode("AXStaticText", strings: ["AXValue": "Sending to 127.0.0.1:10000 at 1200 messages/second."])
        ])
    }

    func testRestoresSenderEvenIfCancelledAfterFirstPress() async throws {
        var transitions: [String] = []
        toggle.onPress = { [toggle] in
            let value = toggle.text == "1" ? "0" : "1"
            toggle.strings["AXValue"] = value
            transitions.append(value)
            if value == "0" {
                withUnsafeCurrentTask { $0?.cancel() }
            }
            return false // An AX timeout need not mean the press was lost.
        }
        let group = sender()
        try await Task { @MainActor in
            try await DjayOSCSettings.restart(in: group) { transitions.isEmpty }
        }.value
        XCTAssertEqual(transitions, ["0", "1"])
    }

    func testDoesNotReenableSenderIfDestinationChangesAfterTurningOff() async {
        let group = sender()
        let host = group.children[2] as? FakeNode
        var presses = 0
        toggle.onPress = { [toggle] in
            presses += 1
            toggle.strings["AXValue"] = "0"
            host?.strings["AXValue"] = "192.168.0.1"
            return true
        }
        do {
            try await DjayOSCSettings.restart(in: group) { true }
            XCTFail("Should have refused to enable OSC on a different destination")
        } catch {
            XCTAssertEqual(error as? DjayOSCSettings.Failure, .restore)
        }
        XCTAssertEqual(presses, 1)
    }

    func testDoesNotTurnOffSenderIfSafetyChangesWhileReadingSettings() async {
        var checks = 0
        toggle.onPress = { XCTFail("must leave the sender alone"); return false }
        do {
            try await DjayOSCSettings.restart(in: sender()) {
                checks += 1
                return checks == 1
            }
            XCTFail("Should have refused to interrupt the sender")
        } catch {
            XCTAssertEqual(error as? DjayOSCSettings.Failure, .interrupted)
        }
    }

    func testRefusesChangedDestinationDisabledSenderAndLatePlaybackBeforePress() async {
        toggle.onPress = { XCTFail("must leave the sender alone"); return false }
        func refuse(_ group: FakeNode, allowed: Bool = true, failure: DjayOSCSettings.Failure = .destination) async {
            do {
                try await DjayOSCSettings.restart(in: group) { allowed }
                XCTFail("Should have refused the restart")
            } catch {
                XCTAssertEqual(error as? DjayOSCSettings.Failure, failure)
            }
        }
        await refuse(sender(host: "192.168.0.1"))
        await refuse(sender(port: "10001"))
        await refuse(sender(), allowed: false, failure: .interrupted)
        toggle.strings["AXValue"] = "0"
        await refuse(sender())
    }
}
