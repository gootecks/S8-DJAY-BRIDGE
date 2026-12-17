@testable import DjaySidebar
import XCTest

@MainActor
final class DjayOSCSettingsTests: XCTestCase {
    func testRestartsSenderWithoutTogglingEnableOSC() async throws {
        let sender = SenderFixture()
        try await DjayOSCSettings.restart(in: sender.group) {}
        XCTAssertEqual(sender.actions, ["Stop", "Start"])
        XCTAssertEqual(sender.status.text, SenderFixture.sending)
    }

    func testRestoresSenderEvenIfCancelledAfterFirstPress() async throws {
        let sender = SenderFixture()
        sender.onStop = { withUnsafeCurrentTask { $0?.cancel() } }
        try await Task { @MainActor in
            try await DjayOSCSettings.restart(in: sender.group) {
                if !sender.actions.isEmpty {
                    throw DjayOSCSettings.Failure.interrupted
                }
            }
        }.value
        XCTAssertEqual(sender.actions, ["Stop", "Start"])
    }

    func testDoesNotRestartSenderIfDestinationChangesAfterTurningOff() async {
        let sender = SenderFixture()
        sender.onStop = { [host = sender.host] in host.strings["AXValue"] = "192.168.0.1" }
        do {
            try await DjayOSCSettings.restart(in: sender.group) {}
            XCTFail("Should have refused to start on a different destination")
        } catch {
            XCTAssertEqual(error as? DjayOSCSettings.Failure, .restore)
        }
        XCTAssertEqual(sender.actions, ["Stop"])
    }

    func testDoesNotTurnOffSenderIfSafetyChangesWhileReadingSettings() async {
        let sender = SenderFixture()
        var checks = 0
        do {
            try await DjayOSCSettings.restart(in: sender.group) {
                checks += 1
                if checks != 1 {
                    throw DjayOSCSettings.Failure.interrupted
                }
            }
            XCTFail("Should have refused to interrupt the sender")
        } catch {
            XCTAssertEqual(error as? DjayOSCSettings.Failure, .interrupted)
        }
        XCTAssertTrue(sender.actions.isEmpty)
    }

    func testRefusesStoppedSenderAndOtherDestinationsOrControls() async {
        func refuse(_ configure: (SenderFixture) -> Void) async {
            let sender = SenderFixture()
            configure(sender)
            do {
                try await DjayOSCSettings.restart(in: sender.group) {}
                XCTFail("Should have refused the restart")
            } catch {
                XCTAssertEqual(error as? DjayOSCSettings.Failure, .destination)
            }
            XCTAssertTrue(sender.actions.isEmpty)
        }
        await refuse { $0.host.strings["AXValue"] = "192.168.0.1" }
        await refuse { $0.status.strings["AXValue"] = "Sending to 192.168.0.1:10000 at 100 messages/second." }
        await refuse { $0.status.strings["AXValue"] = "Not sending" }
        await refuse { $0.toggle.strings["AXValue"] = "0" }
        await refuse { $0.stop.strings["AXDescription"] = "Restart" }
        await refuse { $0.group.children.append(FakeNode("AXButton")) }
    }
}

@MainActor
private final class SenderFixture {
    static let sending = "Sending to 127.0.0.1:10000 at 1200 messages/second."
    let toggle = FakeNode("AXCheckBox", strings: ["AXValue": "1", "AXEnabled": "1"])
    let host = FakeNode("AXTextField", strings: ["AXValue": "127.0.0.1"])
    let status = FakeNode("AXStaticText", strings: ["AXValue": sending])
    let stop = FakeNode("AXButton", strings: ["AXDescription": "Stop", "AXEnabled": "1"])
    let group: FakeNode
    var onStop: () -> Void = {}
    private(set) var actions: [String] = []

    init() {
        group = FakeNode("AXGroup", children: [
            FakeNode("AXStaticText", strings: ["AXValue": "Enable OSC"]), toggle,
            FakeNode("AXStaticText", strings: ["AXValue": "IP address"]), host,
            FakeNode("AXStaticText", strings: ["AXValue": "Port"]),
            FakeNode("AXTextField", strings: ["AXValue": "10000"]),
            FakeNode("AXStaticText", strings: ["AXValue": "Status"]), status, stop
        ])
        toggle.onPress = {
            XCTFail("Enable OSC is a preference, not the sender command")
            return false
        }
        stop.onPress = { [weak self] in
            guard let self else { return false }
            actions.append("Stop")
            status.strings["AXValue"] = "Not sending"
            let start = FakeNode("AXButton", strings: ["AXDescription": "Start", "AXEnabled": "1"])
            start.onPress = { [weak self] in
                guard let self else { return false }
                actions.append("Start")
                status.strings["AXValue"] = Self.sending
                group.children[group.children.count - 1] = stop
                return true
            }
            group.children[group.children.count - 1] = start
            onStop()
            return false // An AX timeout need not mean the press was lost.
        }
    }
}
