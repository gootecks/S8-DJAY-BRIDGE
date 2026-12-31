import Combine
@testable import DJRig
import Foundation
import S8Views
import XCTest

@MainActor
final class PerformanceFaultTests: XCTestCase {
    func testSecondaryFaultsAndInvalidImportDoNotInterruptPrimaryControls() async throws {
        let rig = try makeRig()
        await ready(rig) { rig.model.launch() }
        await ready(rig) { rig.model.startConfirmed() }
        let bridge = try XCTUnwrap(rig.hardware.driver.line)
        bridge("S8_BRIDGE_STATUS endpoint")
        bridge("S8_BRIDGE_STATUS input")
        let model = rig.model
        let monitor = model.preflight
        let binding = RigBinding(
            id: "cue", control: "left.button.6", scope: .device, match: "*", midi: "midi.2.note.60"
        )
        try model.shows.stage(bindings: [binding], macros: [], layout: nil)
        try model.shows.promote()
        let original = try model.shows.packageData(of: model.shows.active)
        var expected: [[UInt8]] = []
        func checkPrimary(line: UInt = #line) {
            bridge("S8_CONTROL display_button left 6 down")
            bridge("S8_CONTROL display_button left 6 up")
            expected += [[0x91, 60, 127], [0x81, 60, 0]]
            XCTAssertEqual(rig.midi.backend.sent, expected, line: line)
        }

        simulateLockedSecondaryFaults(rig, checkPrimary: checkPrimary)

        XCTAssertFalse(monitor.select(.daw, source: nil))
        XCTAssertFalse(monitor.restoreLastWorking())
        monitor.restart()
        XCTAssertEqual(status(monitor, "daw"), .ready, "a locked restart must not discard fresh input")
        model.setBrowseRoute(.left)
        model.setLayoutDocument(RigLayoutDocument(name: "Denied", layout: .standard))
        XCTAssertEqual(model.workspace.browseRoute, .none)
        XCTAssertNotEqual(model.workspace.layoutDocument.name, "Denied")
        XCTAssertThrowsError(try model.shows.importPackage(data: original))
        model.select(3, on: .left)
        XCTAssertEqual(model.workspace.pinnedDeck(.left), 3)
        checkPrimary()

        monitor.unlock()
        XCTAssertEqual(rig.store.load().lastWorking["daw"]?.id, InertMIDIBackend.daw.id)
        model.setLayoutDocument(RigLayoutDocument(name: "Allowed", layout: .standard))
        XCTAssertEqual(model.workspace.layoutDocument.name, "Allowed")
        XCTAssertThrowsError(try model.shows.importPackage(data: Data("{\"schema\":999}".utf8)))
        XCTAssertNil(model.shows.staged)
        XCTAssertEqual(try model.shows.packageData(of: model.shows.active), original)
        checkPrimary()
    }

    private func simulateLockedSecondaryFaults(_ rig: FaultRig, checkPrimary: (UInt) -> Void) {
        let model = rig.model
        let monitor = model.preflight
        let pad = InertMIDIBackend.launchpad
        let daw = InertMIDIBackend.daw
        XCTAssertTrue(monitor.select(.launchpad, source: pad))
        XCTAssertTrue(monitor.select(.daw, source: daw))
        let stored = rig.store.load()
        monitor.lock()
        rig.feed.readout = provider(state: .receiving, age: 10)
        model.poll()
        XCTAssertEqual(status(monitor, "service"), .ready)
        rig.clock.date.addTimeInterval(11)
        model.poll() // A new poll can carry the same fresh evidence; it is not a stale observer.
        rig.midi.backend.emit(daw, [0x90, 64, 127])
        XCTAssertEqual(status(monitor, "daw"), .ready)
        XCTAssertEqual(status(monitor, "launchpad"), .warning)
        XCTAssertEqual(monitor.level, .partial)
        XCTAssertEqual(rig.store.load(), stored, "new proof is not written while locked")
        checkPrimary(#line)

        rig.midi.setSources([])
        rig.feed.readout = provider(state: .stale, age: 2000)
        model.poll()
        XCTAssertTrue(model.panels.readout.isServiceConnected)
        XCTAssertEqual(status(monitor, "service"), .warning)
        XCTAssertEqual(monitor.level, .down)
        XCTAssertEqual(monitor.selections[.launchpad]?.id, pad.id)
        XCTAssertEqual(monitor.selections[.daw]?.id, daw.id)
        checkPrimary(#line)

        rig.midi.setSources([daw])
        XCTAssertEqual(status(monitor, "daw"), .pending, "the returned endpoint must prove input again")
        rig.midi.backend.emit(daw, [0xB0, 11, 40])
        XCTAssertEqual(status(monitor, "daw"), .ready)
        rig.feed.readout = provider(state: .receiving, age: nil)
        model.poll()
        XCTAssertEqual(status(monitor, "service"), .warning, "a baseline without current evidence is insufficient")
        checkPrimary(#line)
    }

    func testColdStartRefreshRequiresAnIdleUnlockedRigAndConnectedReceiver() async throws {
        let rig = try makeRig()
        let model = rig.model
        await ready(rig) { model.launch() }
        XCTAssertFalse(model.canRefreshTitles)
        rig.feed.readout = provider(state: .receiving, age: nil)
        model.poll()
        XCTAssertTrue(model.canRefreshTitles)
        model.preflight.lock()
        XCTAssertFalse(model.canRefreshTitles)
        model.preflight.unlock()
        await ready(rig) { model.startConfirmed() }
        rig.hardware.driver.line?("S8_BRIDGE_STATUS endpoint")
        rig.hardware.driver.line?("S8_BRIDGE_STATUS input")
        XCTAssertFalse(model.canRefreshTitles)
        await model.shutdown()
        XCTAssertFalse(model.canRefreshTitles)
    }

    func testLockAtEffectTimeRefusesQueuedStopAndServiceRetryButNotQuit() async throws {
        let rig = try makeRig()
        await ready(rig) { rig.model.launch() }
        await ready(rig) { rig.model.startConfirmed() }
        rig.hardware.driver.line?("S8_BRIDGE_STATUS endpoint")
        rig.hardware.driver.line?("S8_BRIDGE_STATUS input")
        let model = rig.model
        XCTAssertTrue(model.canStop)
        XCTAssertTrue(model.canRetryService)
        let serviceStopped = expectation(description: "queued retry must not stop djaykit")
        serviceStopped.isInverted = true
        let serviceObservation = model.service.$status
            .filter { $0.contains("Service monitoring stopped") }
            .sink { _ in serviceStopped.fulfill() }
        let bridgeStopping = expectation(description: "queued stop must not stop the bridge")
        bridgeStopping.isInverted = true
        let hardwareObservation = model.hardware.$status.filter { $0 == "Stopping hardware…" }.sink { _ in
            bridgeStopping.fulfill()
        }
        model.stop()
        model.retryService()
        model.preflight.lock()
        await fulfillment(of: [serviceStopped, bridgeStopping], timeout: 0.15)
        serviceObservation.cancel()
        hardwareObservation.cancel()
        XCTAssertTrue(model.hardware.isRunning)
        XCTAssertFalse(model.retryingService)
        XCTAssertEqual(rig.hardware.agent.events, [.stop])
        rig.hardware.driver.line?("S8_RIG deck right 4")
        XCTAssertEqual(model.workspace.deck(.right), 4)

        await model.shutdown()
        XCTAssertTrue(model.hardware.isIdle)
        XCTAssertEqual(rig.hardware.agent.events, [.stop, .restore])
    }

    func testStartupAndManualRecoveryDoNotRestoreWhileLocked() async throws {
        let rig = try makeRig()
        try RigFileLease(directory: rig.hardware.directory).save(RigSavedState(restoreAgent: true))
        rig.hardware.agent.running = false
        let model = rig.model
        await ready(rig) {
            model.launch()
            model.preflight.lock()
        }
        XCTAssertTrue(model.hardware.needsRecovery)
        XCTAssertTrue(rig.hardware.agent.events.isEmpty)
        model.preflight.unlock()
        XCTAssertTrue(model.canRetryRecovery)

        let restoring = expectation(description: "queued recovery must not restore the agent")
        restoring.isInverted = true
        let observation = model.hardware.$status.filter { $0 == "Restoring NIHardwareAgent…" }.sink { _ in
            restoring.fulfill()
        }
        model.retryRecovery()
        model.preflight.lock()
        await fulfillment(of: [restoring], timeout: 0.15)
        observation.cancel()
        XCTAssertTrue(rig.hardware.agent.events.isEmpty)
        XCTAssertTrue(model.hardware.needsRecovery)

        model.preflight.unlock()
        await ready(rig) { model.retryRecovery() }
        XCTAssertEqual(rig.hardware.agent.events, [.restore])
        XCTAssertFalse(model.hardware.needsRecovery)
    }

    func testLockedStartDoesNotInstallAndOnlyUsesAValidatedMapping() async throws {
        let rig = try makeRig(installed: false)
        await ready(rig) { rig.model.launch() }
        let model = rig.model
        let selected = rig.hardware.destination("Kontrol S8 Bridge r9")
        let alternate = rig.hardware.destination("Kontrol S8 Bridge Evan r5")
        await ready(rig) {
            model.startConfirmed()
            model.preflight.lock()
        }
        XCTAssertTrue(model.hardware.failure?.contains("Unlock performance") == true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: selected.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: alternate.path))
        XCTAssertTrue(rig.hardware.agent.events.isEmpty)

        let invalid = Data("invalid mapping".utf8)
        try invalid.write(to: selected)
        await ready(rig) { model.startConfirmed() }
        XCTAssertTrue(model.hardware.failure?.contains("Unlock performance") == true)
        XCTAssertEqual(try Data(contentsOf: selected), invalid)
        XCTAssertTrue(rig.hardware.agent.events.isEmpty)

        let valid: [String: Any] = [
            "endpointName": S8MappingDocument.endpoint,
            "controls": [["midiChannel": 0, "midiMessageType": 1, "midiData": 60, "keyPath": "turntable1.playPause"]]
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: valid, format: .xml, options: 0)
        try data.write(to: selected)
        await ready(rig) { model.startConfirmed() }
        XCTAssertEqual(rig.hardware.driver.layouts, ["default"])
        XCTAssertEqual(try Data(contentsOf: selected), data)
        XCTAssertFalse(FileManager.default.fileExists(atPath: alternate.path))
        XCTAssertTrue(model.isLocked)
    }

    func testMissingDeckBesideThreeFreshEmptyDecksRefusesConfirmedRefresh() async throws {
        let rig = try makeRig()
        let model = rig.model
        let empty = RigDeckReading(
            loadGeneration: 1, observationAgeMilliseconds: 0, hasLoadedTrack: false, observedPlaying: false
        )
        rig.feed.readout = RigReadout(
            health: "Live",
            decks: [2: DeckSnapshot(deck: 2), 3: DeckSnapshot(deck: 3), 4: DeckSnapshot(deck: 4)],
            source: RigSourceReading(sessionId: rigSession, state: .receiving, observationAgeMilliseconds: 0),
            deckReadings: [2: empty, 3: empty, 4: empty]
        )
        await ready(rig) { model.launch() }

        XCTAssertTrue(model.panels.readout.needsSenderRefresh)
        XCTAssertFalse(model.canRefreshTitles)
        model.refreshTitlesConfirmed()
        XCTAssertNil(model.titleRefresh)
        XCTAssertTrue(model.refreshFailure?.contains("Waiting for deck frames") == true)
    }

    func testActiveSourceBecomingStaleRefusesConfirmedRefreshEvenWithoutDeckFrames() async throws {
        let rig = try makeRig()
        let model = rig.model
        rig.feed.readout = provider(state: .receiving, age: 0)
        await ready(rig) { model.launch() }
        XCTAssertTrue(model.canRefreshTitles)

        rig.feed.readout = provider(state: .stale, age: 2000)
        model.poll()
        XCTAssertTrue(model.panels.readout.isServiceConnected)
        XCTAssertFalse(model.canRefreshTitles)
        model.refreshTitlesConfirmed()
        XCTAssertNil(model.titleRefresh)
        XCTAssertTrue(model.refreshFailure?.contains("Waiting for deck frames") == true)
    }

    func testConfirmedTitleRefreshWithColdReceiverReachesOwnershipCheck() async throws {
        let rig = try makeRig()
        let model = rig.model
        rig.feed.readout = provider(state: .unknown, age: nil)
        await ready(rig) { model.launch() }

        for deck in 1 ... 4 {
            XCTAssertEqual(model.panels.readout.recoveryStatus(for: deck), "No deck frame received")
        }
        XCTAssertNil(model.panels.readout.stoppedStartupEvidence)
        XCTAssertTrue(model.canRefreshTitles)
        model.refreshTitlesConfirmed()
        let refresh = try XCTUnwrap(model.titleRefresh)
        await refresh.value

        XCTAssertEqual(
            model.refreshFailure,
            "DJ Rig could not verify that its receiver owns both ports. OSC was not changed."
        )
    }

    func testTitleRefreshNamesControllerEditorRefusal() {
        let probe = HardwareProbe()
        probe.editorRunning = true
        XCTAssertThrowsError(try RigTitleRecovery.requireSafeApplications(probe, forwarding: false)) { error in
            XCTAssertEqual(
                error.localizedDescription,
                "Controller Editor is open. Save your changes and quit it to refresh titles."
            )
        }
    }

    func makeRig(installed: Bool = true) throws -> FaultRig {
        let rig = try FaultRig(installed: installed)
        addTeardownBlock { await rig.teardown() }
        return rig
    }

    func ready(_ rig: FaultRig, after action: () -> Void) async {
        let ready = expectation(description: "rig returns to ready")
        let observation = rig.model.$phase.dropFirst().first(where: { $0 == .ready }).sink { _ in ready.fulfill() }
        action()
        await fulfillment(of: [ready], timeout: 1)
        observation.cancel()
    }

    private func status(_ monitor: RigPreflightMonitor, _ id: String) -> RigPreflightStatus? {
        monitor.items.first { $0.id == id }?.status
    }

    func provider(state: HubFrame.SourceState, age: Double?) -> RigReadout {
        RigReadout(
            health: state == .receiving && age != nil ? "Live" : "No telemetry", decks: [:],
            source: RigSourceReading(sessionId: "fault-provider", state: state, observationAgeMilliseconds: age)
        )
    }
}

@MainActor
final class FaultRig {
    let hardware: HardwareFixture
    let midi = FaultMIDI()
    let feed = FaultFeed()
    let clock: FaultClock
    let store: RigPreflightStore
    let model: RigModel
    private let suite = "PerformanceFaults-\(UUID().uuidString)"
    private let defaults: UserDefaults

    init(installed: Bool) throws {
        hardware = try HardwareFixture(installed: installed)
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        store = RigPreflightStore(url: hardware.directory.appendingPathComponent("preflight.json"))
        let clock = FaultClock()
        self.clock = clock
        let preflight = RigPreflightMonitor(backend: midi, store: store, now: { clock.date })
        model = RigModel(
            defaults: defaults, shows: RigShows(store: ShowArchiveStore(directory: hardware.directory)),
            preflight: preflight, hardware: hardware.makeHardware(), service: RigService(runtime: FaultService()),
            session: RigSession(feed: feed)
        )
    }

    func teardown() async {
        if model.phase != .quitting {
            await model.shutdown()
        }
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: hardware.directory)
    }
}

@MainActor
final class FaultMIDI: RigMIDIBackend {
    let backend = InertMIDIBackend()
    var onSetupChange: (@MainActor () -> Void)?
    private var available = [InertMIDIBackend.launchpad, InertMIDIBackend.daw]

    func start() throws {
        try backend.start()
    }

    func stop() {
        backend.stop()
    }

    func sources() -> [RigMIDISource] {
        available
    }

    func connect(_ source: Int32, handler: @escaping @MainActor (RigMIDIMessage) -> Void) -> Bool {
        backend.connect(source, handler: handler)
    }

    func disconnect(_ source: Int32) {
        backend.disconnect(source)
    }

    func send(_ bytes: [UInt8]) -> Bool {
        backend.send(bytes)
    }

    func setSources(_ sources: [RigMIDISource]) {
        available = sources
        onSetupChange?()
    }
}

@MainActor
final class FaultFeed: RigFeeding {
    var readout = RigReadout(health: "Offline", decks: [:])
    func start() {}
    func stop() {}
    func snapshot() -> RigReadout {
        readout
    }
}

final class FaultClock {
    var date = Date(timeIntervalSinceReferenceDate: 1000)
}

@MainActor
private struct FaultService: RigServiceRuntime {
    func acquire() async throws -> (any RigServiceLease)? {
        nil
    }

    func ports() async -> RigServicePorts {
        .unverified
    }

    func launchBundled(holding _: any RigServiceLease) async throws -> (any RigServiceChild)? {
        nil
    }

    func pause(milliseconds: UInt64) async throws {
        try await Task.sleep(nanoseconds: milliseconds * 1_000_000)
    }
}
