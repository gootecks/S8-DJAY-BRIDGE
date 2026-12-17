import Combine
@testable import DJRig
import Foundation
import S8Views
import XCTest

@MainActor
final class RigHardwareTests: XCTestCase {
    private func makeFixture(installed: Bool = true) throws -> HardwareFixture {
        let fixture = try HardwareFixture(installed: installed)
        addTeardownBlock { [directory = fixture.directory] in
            try FileManager.default.removeItem(at: directory)
        }
        return fixture
    }

    func testDjayDetectionAcceptsBothDistributionsButNotHelpers() {
        XCTAssertTrue(RigLiveProbe.isDjay("com.algoriddim.djay-iphone-free"))
        XCTAssertTrue(RigLiveProbe.isDjay("com.algoriddim.djay-iphone-pro"))
        XCTAssertFalse(RigLiveProbe.isDjay("com.algoriddim.djay-iphone-free.helper"))
        XCTAssertFalse(RigLiveProbe.isDjay(nil))
    }

    func testFirstClickChecksSetupWithoutTakingOverAndRechecksAfterConsent() async throws {
        let fixture = try makeFixture(installed: false)
        let hardware = fixture.makeHardware()
        fixture.probe.editorRunning = true
        XCTAssertThrowsError(try hardware.checkBeforeStart()) { error in
            XCTAssertTrue(error.localizedDescription.contains("quit Controller Editor normally"))
        }
        fixture.probe.editorRunning = false
        try hardware.checkBeforeStart()
        fixture.probe.editorRunning = true
        await hardware.start(layout: "default")
        XCTAssertTrue(hardware.failure?.contains("quit Controller Editor normally") == true)
        XCTAssertTrue(fixture.agent.events.isEmpty)
        XCTAssertTrue(fixture.driver.layouts.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.destination("Kontrol S8 Bridge r9").path))
    }

    func testBridgeStartupFailureRetainsRustErrorAfterExit() async throws {
        let fixture = try makeFixture()
        let hardware = fixture.makeHardware()
        await hardware.start(layout: "default")
        fixture.driver.line?("Error: no Kontrol S8 HID collection found")
        fixture.driver.line?("Caused by:")
        fixture.driver.exit?(1)
        await hardware.stop()
        XCTAssertTrue(hardware.failure?.contains("no Kontrol S8 HID collection found") == true)
        XCTAssertEqual(fixture.agent.events, [.stop, .restore])
    }

    func testPreflightDoesNotTouchAgentOrInstallMappingsWhileV1Runs() async throws {
        let fixture = try makeFixture(installed: false)
        fixture.probe.competitors = ["Kontrol S8 Bridge (V1)"]
        let hardware = fixture.makeHardware()
        await hardware.start(layout: "default")
        XCTAssertTrue(hardware.status.contains("Kontrol S8 Bridge (V1)"))
        XCTAssertTrue(fixture.agent.events.isEmpty)
        XCTAssertTrue(fixture.driver.layouts.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.destination("Kontrol S8 Bridge r9").path))
    }

    func testMappingInstallKeepsExistingEditsAndRequiresNewDjayProcessAcrossOwners() async throws {
        let fixture = try makeFixture(installed: false)
        let rollback = fixture.destination("Kontrol S8 Bridge Evan r4")
        try Data("rollback".utf8).write(to: rollback)
        let custom = fixture.destination("Kontrol S8 Bridge Evan r5")
        try Data("user mapping".utf8).write(to: custom)
        let hardware = fixture.makeHardware()
        await hardware.start(layout: "evan")
        XCTAssertTrue(hardware.status.contains("Restart djay Pro"))
        XCTAssertTrue(hardware.status.contains("select Kontrol S8 Bridge Evan r5"))
        XCTAssertTrue(hardware.status.contains("r4 stays as rollback"))
        XCTAssertEqual(try Data(contentsOf: rollback), Data("rollback".utf8))
        XCTAssertEqual(try Data(contentsOf: custom), Data("user mapping".utf8))
        let installed = fixture.destination("Kontrol S8 Bridge r9")
        XCTAssertEqual(try Data(contentsOf: installed), Data("frozen mapping".utf8))
        let reopened = fixture.makeHardware()
        await reopened.start(layout: "evan")
        XCTAssertTrue(reopened.status.contains("Restart djay Pro"))
        XCTAssertTrue(fixture.agent.events.isEmpty)
        XCTAssertTrue(fixture.driver.layouts.isEmpty)
        fixture.probe.djay = ["replacement"]
        await reopened.start(layout: "evan")
        XCTAssertEqual(fixture.driver.layouts, ["evan"])
        await reopened.stop()
    }

    func testEvanUpgradePreservesTheOldKitMappingAndOnlyRequestsRestartAfterConsent() throws {
        let fixture = try makeFixture(installed: false)
        let old = fixture.destination("Kontrol S8 Bridge Evan")
        try Data("edited".utf8).write(to: old)
        let mappings = RigMappings(
            source: fixture.directory.appendingPathComponent("bundle"),
            destination: old.deletingLastPathComponent()
        )
        let plan = try mappings.prepare(.evan)
        var restart = false
        let recordRestart = { restart = true }
        XCTAssertThrowsError(try plan.installMissing(confirm: { _ in false }, beforeCopying: recordRestart))
        XCTAssertFalse(restart)
        XCTAssertEqual(try Data(contentsOf: old), Data("edited".utf8))
        XCTAssertTrue(try plan.installMissing(confirm: { _ in true }, beforeCopying: recordRestart))
        XCTAssertTrue(restart)
        let backup = fixture.directory.appendingPathComponent("Kontrol S8 Bridge old")
            .appendingPathComponent(old.lastPathComponent)
        XCTAssertEqual(try Data(contentsOf: backup), Data("edited".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
        let installed = fixture.destination("Kontrol S8 Bridge Evan r5")
        XCTAssertEqual(try Data(contentsOf: installed), Data("frozen mapping".utf8))
    }

    func testLeaseRejectsSecondStartWhileFirstOwnerHasHardware() async throws {
        let fixture = try makeFixture()
        let first = fixture.makeHardware()
        let second = fixture.makeHardware()
        await first.start(layout: "default")
        await second.start(layout: "evan")
        XCTAssertTrue(second.status.contains("Another DJ Rig instance owns the hardware"))
        XCTAssertEqual(fixture.driver.layouts, ["default"])
        XCTAssertEqual(fixture.agent.events, [.stop])
        await first.stop()
        await second.start(layout: "evan")
        XCTAssertEqual(fixture.driver.layouts, ["default", "evan"])
        await second.stop()
    }

    func testStopWhileAgentIsStoppingWaitsForRestoreWithoutLaunching() async throws {
        let fixture = try makeFixture()
        let hardware = fixture.makeHardware()
        let agentStopping = expectation(description: "agent stop is in flight")
        fixture.agent.onStop = { agentStopping.fulfill() }
        let starting = Task { await hardware.start(layout: "default") }
        await fulfillment(of: [agentStopping], timeout: 1)
        let stopping = expectation(description: "hardware accepted stop during start")
        let observation = hardware.$status.filter { $0 == "Stopping hardware…" }.first().sink { _ in
            stopping.fulfill()
        }
        let stopped = Task { await hardware.stop() }
        await fulfillment(of: [stopping], timeout: 1)
        fixture.agent.releaseStop()
        await stopped.value
        await starting.value
        observation.cancel()
        XCTAssertTrue(hardware.isIdle)
        XCTAssertTrue(fixture.driver.layouts.isEmpty)
        XCTAssertEqual(fixture.agent.events, [.stop, .restore])
        XCTAssertFalse(hardware.needsRecovery)
    }

    func testCancelledStartWithBrowseAssignedClearsRecoveryWithoutLaunching() async throws {
        let fixture = try makeFixture()
        let hardware = fixture.makeHardware()
        let agentStopping = expectation(description: "agent stop is in flight")
        fixture.agent.onStop = { agentStopping.fulfill() }
        let starting = Task { await hardware.start(layout: "default", browseRoute: .left) }
        await fulfillment(of: [agentStopping], timeout: 1)

        starting.cancel()
        fixture.agent.releaseStop()
        await starting.value

        XCTAssertTrue(hardware.isIdle)
        XCTAssertNil(hardware.failure)
        XCTAssertTrue(fixture.driver.layouts.isEmpty)
        XCTAssertEqual(fixture.agent.events, [.stop, .restore])
        XCTAssertFalse(hardware.needsRecovery)
    }

    func testRechecksForOtherOwnersAfterAgentStops() async throws {
        let fixture = try makeFixture()
        let hardware = fixture.makeHardware()
        let agentStopping = expectation(description: "agent stop is in flight")
        fixture.agent.onStop = { agentStopping.fulfill() }
        let starting = Task { await hardware.start(layout: "default") }
        await fulfillment(of: [agentStopping], timeout: 1)
        fixture.probe.competitors = ["S8Host"]
        fixture.agent.releaseStop()
        await starting.value
        XCTAssertTrue(fixture.driver.layouts.isEmpty)
        XCTAssertEqual(fixture.agent.events, [.stop])
        XCTAssertTrue(hardware.needsRecovery)
        XCTAssertEqual(hardware.status.components(separatedBy: "Quit S8Host").count, 2)
        fixture.probe.competitors = []
        await hardware.recover()
        XCTAssertEqual(fixture.agent.events, [.stop, .restore])
        XCTAssertFalse(hardware.needsRecovery)
    }

    func testEditorReopeningWhileAgentStopsPreventsBridgeLaunch() async throws {
        let fixture = try makeFixture()
        let hardware = fixture.makeHardware()
        let agentStopping = expectation(description: "agent stop is in flight")
        fixture.agent.onStop = { agentStopping.fulfill() }
        let starting = Task { await hardware.start(layout: "default") }
        await fulfillment(of: [agentStopping], timeout: 1)

        fixture.probe.editorRunning = true
        fixture.agent.releaseStop()
        await starting.value
        XCTAssertTrue(hardware.failure?.contains("quit Controller Editor normally") == true)
        XCTAssertTrue(fixture.driver.layouts.isEmpty)
        XCTAssertEqual(fixture.agent.events, [.stop, .restore])
        XCTAssertTrue(fixture.agent.running)
    }
}

// MARK: - Running bridge feedback

extension RigHardwareTests {
    func testFramesStartAtEndpointBeforeInputAndKeepMappingVisibleOnLEDFailure() async throws {
        let fixture = try makeFixture()
        let hardware = fixture.makeHardware()
        let (left, right) = (fixture.left, fixture.right)
        hardware.present(left: left, right: right)
        await hardware.start(layout: "default")
        hardware.present(left: left, right: right)
        XCTAssertTrue(fixture.driver.frames.isEmpty)
        fixture.driver.line?("INFO MIDI_FULL_READY")
        XCTAssertFalse(hardware.isRunning)
        fixture.driver.line?("S8_BRIDGE_STATUS endpoint")
        hardware.present(left: left, right: right)
        XCTAssertEqual(fixture.driver.frames, [[left, right]])
        XCTAssertFalse(hardware.isRunning)
        XCTAssertTrue(hardware.status.contains("Move a control"))
        fixture.driver.line?("S8_BRIDGE_STATUS input")
        fixture.driver.line?("WARN S8_LEDS_DISABLED")
        XCTAssertTrue(hardware.isRunning)
        XCTAssertTrue(hardware.status.contains("djay MIDI unverified"))
        XCTAssertTrue(hardware.status.contains("Stop then Start S8"))
        XCTAssertTrue(hardware.status.contains("Deck LEDs are off"))
        XCTAssertTrue(hardware.status.contains("select Kontrol S8 Bridge r9"))
        hardware.present(left: left, right: right)
        XCTAssertEqual(fixture.driver.frames, [[left, right], [left, right]])
        await hardware.stop()
        hardware.present(left: left, right: right)
        XCTAssertEqual(fixture.driver.frames, [[left, right], [left, right]])
    }

    func testReadFailureStopsFramesSentBeforeInput() async throws {
        let fixture = try makeFixture()
        let hardware = fixture.makeHardware()
        let (left, right) = (fixture.left, fixture.right)
        await hardware.start(layout: "default")
        fixture.driver.line?("S8_BRIDGE_STATUS endpoint")
        hardware.present(left: left, right: right)
        fixture.driver.line?("S8_BRIDGE_STATUS read_failed IOHID 0xe00002c0")
        hardware.present(left: left, right: right)
        XCTAssertFalse(hardware.panelsReady)
        XCTAssertEqual(fixture.driver.frames, [[left, right]])
        await hardware.stop()
    }

    func testTerminalScreenFailureKeepsMIDIAliveAndRequiresRestartToResumeFrames() async throws {
        let fixture = try makeFixture()
        let hardware = fixture.makeHardware()
        let (left, right) = (fixture.left, fixture.right)
        await hardware.start(layout: "default")
        fixture.driver.line?("S8_BRIDGE_STATUS endpoint")
        fixture.driver.line?("S8_BRIDGE_STATUS input")
        hardware.present(left: left, right: right)
        fixture.driver.line?("S8_SCREEN_STATUS failed could not claim interface 6")
        fixture.driver.line?("Error: later bridge diagnostic")
        hardware.present(left: RigPageInput(page: .deck, deck: DeckSnapshot(deck: 1, title: "Next")), right: right)
        XCTAssertTrue(hardware.isRunning)
        XCTAssertTrue(hardware.feedbackAvailable)
        XCTAssertTrue(hardware.status.contains("S8 panels stopped: could not claim interface 6"))
        XCTAssertTrue(hardware.status.contains("Restart hardware to retry"))
        XCTAssertEqual(fixture.driver.frames, [[left, right]])
        await hardware.stop()
        await hardware.start(layout: "default")
        fixture.driver.line?("S8_BRIDGE_STATUS endpoint")
        fixture.driver.line?("S8_BRIDGE_STATUS input")
        hardware.present(left: left, right: right)
        XCTAssertFalse(hardware.status.contains("S8 panels stopped"))
        XCTAssertEqual(fixture.driver.frames, [[left, right], [left, right]])
        await hardware.stop()
    }

    func testDefaultAndAssignedBrowseRunsKeepControlCallbacksScopedToTheActiveRun() async throws {
        let fixture = try makeFixture()
        let hardware = fixture.makeHardware()
        var lines: [String] = []
        var ended = 0
        hardware.onControl = { lines.append($0) }
        hardware.onControlEnd = { ended += 1 }
        await hardware.start(layout: "default")
        let stale = try XCTUnwrap(fixture.driver.line)
        fixture.driver.line?("S8_RIG deck left 3")
        fixture.driver.line?("S8_BRIDGE_STATUS endpoint")
        fixture.driver.line?("S8_BRIDGE_STATUS input")
        fixture.driver.line?("S8_CONTROL display_button left 2 down")
        fixture.driver.line?("S8_RIGHT not a control")
        XCTAssertEqual(lines, ["S8_RIG deck left 3", "S8_CONTROL display_button left 2 down"])
        XCTAssertTrue(hardware.isRunning)
        XCTAssertFalse(hardware.status.contains("S8_RIG"))
        await hardware.stop()
        XCTAssertEqual(ended, 1)

        await hardware.start(layout: "default", browseRoute: .right)
        stale("S8_RIG browse left 1")
        fixture.driver.line?("S8_BRIDGE_STATUS endpoint")
        stale("S8_BRIDGE_STATUS input")
        XCTAssertFalse(hardware.isRunning)
        fixture.driver.line?("S8_RIG press right up")
        XCTAssertEqual(lines.dropFirst(2), ["S8_RIG press right up"])
        XCTAssertEqual(fixture.driver.browseRoutes, [.none, .right])

        fixture.driver.exit?(1)
        fixture.driver.line?("S8_RIG press right down")
        XCTAssertEqual(lines.last, "S8_RIG press right up")
        await hardware.stop()
        XCTAssertEqual(ended, 2, "Unexpected exits also end native input before a restart")
    }
}

// MARK: - Start and exit recovery

extension RigHardwareTests {
    func testReadFailureBeforeOrAfterFirstInputSurvivesExitAndRecovery() async throws {
        for received in [false, true] {
            let fixture = try makeFixture()
            let hardware = fixture.makeHardware()
            await hardware.start(layout: "default")
            fixture.driver.line?("S8_BRIDGE_STATUS input")
            XCTAssertFalse(hardware.isRunning)
            fixture.driver.line?("S8_BRIDGE_STATUS endpoint")
            if received {
                fixture.driver.line?("S8_BRIDGE_STATUS input")
            }
            XCTAssertEqual(hardware.isRunning, received)
            fixture.driver.line?("S8_BRIDGE_STATUS read_failed IOHIDDevice: 0xe00002c0")
            fixture.driver.line?("Error: read S8 HID input")
            fixture.driver.line?("S8_BRIDGE_STATUS input")
            XCTAssertFalse(hardware.isRunning)
            XCTAssertTrue(hardware.status.contains("IOHIDDevice: 0xe00002c0"))
            fixture.driver.exit?(1)
            await hardware.stop()
            XCTAssertTrue(hardware.failure?.contains("IOHIDDevice: 0xe00002c0") == true)
            XCTAssertEqual(fixture.agent.events, [.stop, .restore])
        }
    }

    func testUnexpectedExitLeavesFailedRestorePendingForAnotherInstance() async throws {
        for running in [false, true] {
            let fixture = try makeFixture()
            let hardware = fixture.makeHardware()
            fixture.agent.runningAfterFailedRestore = running
            await hardware.start(layout: "evan")
            fixture.driver.exit?(7)
            await hardware.stop()
            let expected = running ? "NIHardwareAgent is running" : "Could not restore NIHardwareAgent"
            XCTAssertTrue(hardware.status.contains("exited with status 7"))
            XCTAssertTrue(hardware.status.contains(expected))
            XCTAssertTrue(hardware.needsRecovery)
            let reopened = fixture.makeHardware()
            fixture.agent.runningAfterFailedRestore = nil
            fixture.probe.competitors = ["S8Host"]
            await reopened.recover()
            XCTAssertTrue(reopened.needsRecovery)
            XCTAssertEqual(fixture.agent.events, [.stop, .restore])
            fixture.probe.competitors = []
            fixture.agent.running = true
            await reopened.recover()
            XCTAssertFalse(reopened.needsRecovery)
            XCTAssertEqual(fixture.agent.events, [.stop, .restore, .restore])
        }
    }

    func testLaunchFailureRestoresAgent() async throws {
        let fixture = try makeFixture()
        let hardware = fixture.makeHardware()
        fixture.driver.failLaunch = true
        await hardware.start(layout: "default")
        XCTAssertTrue(hardware.status.contains("Could not start the S8 bridge"))
        XCTAssertEqual(fixture.agent.events, [.stop, .restore])
        XCTAssertFalse(hardware.needsRecovery)
    }

    func testAlreadyStoppedAgentBlocksStartEvenWithEditorClosed() async throws {
        let fixture = try makeFixture()
        let hardware = fixture.makeHardware()
        fixture.agent.running = false

        await hardware.start(layout: "default")

        XCTAssertTrue(hardware.failure?.contains("NIHardwareAgent is not running") == true)
        XCTAssertTrue(fixture.agent.events.isEmpty)
        XCTAssertTrue(fixture.driver.layouts.isEmpty)
        XCTAssertFalse(hardware.needsRecovery)
    }
}
