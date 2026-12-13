import Combine
@testable import DJRig
import Foundation
import S8Agent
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
        let custom = fixture.destination("Kontrol S8 Bridge Evan r4")
        try Data("user mapping".utf8).write(to: custom)
        let hardware = fixture.makeHardware()
        await hardware.start(layout: "evan")
        XCTAssertTrue(hardware.status.contains("Restart djay Pro"))
        XCTAssertTrue(hardware.status.contains("select Kontrol S8 Bridge Evan r4"))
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

    func testRunningSendsFramesOnlyAfterReadyAndKeepsMappingVisibleOnLEDFailure() async throws {
        let fixture = try makeFixture()
        let hardware = fixture.makeHardware()
        let left = DeckSnapshot(deck: 1, title: "Left")
        let right = DeckSnapshot(deck: 2, title: "Right")
        hardware.present(left: left, right: right)
        await hardware.start(layout: "default")
        hardware.present(left: left, right: right)
        XCTAssertTrue(fixture.driver.frames.isEmpty)
        fixture.driver.line?("INFO MIDI_FULL_READY")
        fixture.driver.line?("WARN S8_LEDS_DISABLED")
        XCTAssertTrue(hardware.isRunning)
        XCTAssertTrue(hardware.status.contains("Check that the S8 responds"))
        XCTAssertTrue(hardware.status.contains("Deck LEDs are off"))
        XCTAssertTrue(hardware.status.contains("select Kontrol S8 Bridge r9"))
        hardware.present(left: left, right: right)
        XCTAssertEqual(fixture.driver.frames, [[left, right]])
        await hardware.stop()
        hardware.present(left: left, right: right)
        XCTAssertEqual(fixture.driver.frames, [[left, right]])
    }

    func testTerminalScreenFailureKeepsMIDIAliveAndRequiresRestartToResumeFrames() async throws {
        let fixture = try makeFixture()
        let hardware = fixture.makeHardware()
        let left = DeckSnapshot(deck: 1, title: "Left")
        let right = DeckSnapshot(deck: 2, title: "Right")

        await hardware.start(layout: "default")
        fixture.driver.line?("INFO MIDI_FULL_READY")
        hardware.present(left: left, right: right)
        fixture.driver.line?("S8_SCREEN_STATUS failed could not claim interface 6")
        fixture.driver.line?("Error: later bridge diagnostic")
        hardware.present(left: DeckSnapshot(deck: 1, title: "Next"), right: right)

        XCTAssertTrue(hardware.isRunning)
        XCTAssertTrue(hardware.feedbackAvailable)
        XCTAssertTrue(hardware.status.contains("S8 panels stopped: could not claim interface 6"))
        XCTAssertTrue(hardware.status.contains("Restart hardware to retry"))
        XCTAssertEqual(fixture.driver.frames, [[left, right]])
        await hardware.stop()

        await hardware.start(layout: "default")
        fixture.driver.line?("INFO MIDI_FULL_READY")
        hardware.present(left: left, right: right)
        XCTAssertFalse(hardware.status.contains("S8 panels stopped"))
        XCTAssertEqual(fixture.driver.frames, [[left, right], [left, right]])
        await hardware.stop()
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

@MainActor
private final class HardwareFixture {
    let probe = HardwareProbe()
    let agent = HardwareAgent()
    let driver = HardwareDriver()
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let mappings: RigMappings

    init(installed: Bool = true) throws {
        let bundle = directory.appendingPathComponent("bundle", isDirectory: true)
        let djay = directory.appendingPathComponent("djay", isDirectory: true)
        mappings = RigMappings(source: bundle, destination: djay)
        for folder in [bundle, djay] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        let data = Data("frozen mapping".utf8)
        for name in ["Kontrol S8 Bridge r9", "Kontrol S8 Bridge Evan r4"] {
            try data.write(to: bundle.appendingPathComponent("\(name).djayMidiMapping"))
            if installed {
                try data.write(to: destination(name))
            }
        }
    }

    func makeHardware() -> RigHardware {
        RigHardware(probe: probe, agent: agent, driver: driver, mappings: mappings) { [directory] in
            try RigFileLease(directory: directory)
        }
    }

    func destination(_ name: String) -> URL {
        mappings.destination.appendingPathComponent("\(name).djayMidiMapping")
    }
}

@MainActor
private final class HardwareProbe: RigProbing {
    var competitors: [String] = []
    var djay = ["original"]
    var editorRunning = false

    func competingOwners() -> [String] {
        competitors
    }

    func connectedS8Count() -> Int {
        1
    }

    func blockingApplications() -> [String] {
        []
    }

    func runningDjayInstances() -> [String] {
        djay
    }

    func isControllerEditorRunning() -> Bool {
        editorRunning
    }
}

@MainActor
private final class HardwareAgent: AgentControlling {
    enum Event {
        case stop, restore
    }

    let isInstalled = true
    var running = true
    var runningAfterFailedRestore: Bool?
    var onStop: (() -> Void)?
    private(set) var events: [Event] = []
    private var stopWaiter: CheckedContinuation<Void, Never>?

    func isRunning() -> Bool {
        running
    }

    func stop() async throws {
        events.append(.stop)
        if let onStop {
            await withCheckedContinuation {
                stopWaiter = $0
                onStop()
            }
        }
        running = false
    }

    func releaseStop() {
        onStop = nil
        stopWaiter?.resume()
        stopWaiter = nil
    }

    func restore() async throws {
        events.append(.restore)
        if let runningAfterFailedRestore {
            running = runningAfterFailedRestore
            throw RigHardwareError("fake restore failure")
        }
        running = true
    }
}

@MainActor
private final class HardwareDriver: RigDriving {
    private(set) var layouts: [String] = []
    private(set) var frames: [[DeckSnapshot]] = []
    private(set) var line: (@MainActor (String) -> Void)?
    private(set) var exit: (@MainActor (Int32) -> Void)?
    var failLaunch = false

    func launch(
        layout: String,
        onLine: @escaping @MainActor (String) -> Void,
        onExit: @escaping @MainActor (Int32) -> Void
    ) throws {
        if failLaunch {
            throw RigHardwareError("fake launch failure")
        }
        layouts.append(layout)
        line = onLine
        exit = onExit
    }

    func present(left: DeckSnapshot, right: DeckSnapshot) {
        frames.append([left, right])
    }

    func stop() async {
        exit?(0)
        line = nil
        exit = nil
    }
}
