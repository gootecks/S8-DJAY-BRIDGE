@testable import DJRig
import Foundation
import XCTest

@MainActor
final class RigPreflightControlsTests: RigPreflightTestCase {
    func testRemovalReleasesOnlySecondaryHoldsAndAmbiguousReturnNeverRoutes() throws {
        let midi = FakeMIDI()
        let clock = Clock()
        let monitor = make(midi, clock)
        let fixture = try makeControls(monitor)
        let controls = fixture.controls
        let workspace = fixture.workspace
        let shows = fixture.shows
        let dawTwin = RigMIDISource(id: daw.id, name: pad.name, isOnline: true)
        let unknownTwin = RigMIDISource(id: 30, name: pad.name, isOnline: true)
        let bindings = ["s8", "daw", "launchpad"].enumerated().map { index, role in
            RigBinding(id: role, control: role == "s8" ? "left.button.6" : "midi.1.note.64",
                       scope: .device, match: role, midi: "midi.2.note.\(60 + index)")
        }
        try shows.stage(bindings: bindings, macros: [], layout: nil)
        try shows.promote()
        midi.available = [pad, dawTwin]
        monitor.start()
        defer { monitor.stop() }
        XCTAssertTrue(monitor.select(.launchpad, source: pad))
        XCTAssertTrue(monitor.select(.daw, source: dawTwin))
        let chosen = monitor.selections
        let stalePad = try XCTUnwrap(midi.live[pad.id])
        monitor.observeService(live: false)
        monitor.lock()

        controls.handle("S8_CONTROL display_button left 6 down")
        midi.press(daw.id)
        clock.advance(11)
        monitor.tick()
        XCTAssertEqual(status(monitor, "launchpad"), .warning)
        XCTAssertEqual(status(monitor, "daw"), .ready)
        XCTAssertEqual(monitor.level, .partial)
        midi.press(pad.id)
        XCTAssertEqual(status(monitor, "launchpad"), .ready)

        midi.setSources([])
        let heldThenRemoved: [[UInt8]] = [
            [0x91, 60, 127], [0x91, 61, 127], [0x91, 62, 127], [0x81, 62, 0], [0x81, 61, 0]
        ]
        XCTAssertEqual(midi.sent, heldThenRemoved)
        XCTAssertEqual(monitor.level, .down)
        controls.handle("S8_RIG deck right 4")
        XCTAssertEqual(workspace.deck(.right), 4)

        midi.setSources([unknownTwin])
        midi.press(unknownTwin.id)
        XCTAssertEqual(monitor.level, .down, "a same-named source cannot claim either missing role")
        XCTAssertEqual(midi.sent, heldThenRemoved)
        XCTAssertEqual(monitor.selections, chosen)
        XCTAssertEqual(shows.active.bindings, bindings)
        XCTAssertFalse(monitor.restoreLastWorking())
        XCTAssertThrowsError(try shows.stage(bindings: [], macros: [], layout: nil))

        assertReturn(midi, monitor: monitor, controls: controls, stalePad: stalePad, sent: heldThenRemoved)
    }

    private func assertReturn(
        _ midi: FakeMIDI, monitor: RigPreflightMonitor, controls: RigControls,
        stalePad: @MainActor (RigMIDIMessage) -> Void, sent: [[UInt8]]
    ) {
        midi.setSources([pad])
        stalePad(RigMIDIMessage(kind: .note, channel: 1, number: 64, value: 127))
        XCTAssertEqual(status(monitor, "launchpad"), .pending)
        XCTAssertEqual(midi.sent, sent)
        midi.press(pad.id)
        stalePad(RigMIDIMessage(kind: .note, channel: 1, number: 64, value: 0))
        midi.press(pad.id)
        midi.press(pad.id, 64, 0)
        controls.handle("S8_CONTROL display_button left 6 up")
        XCTAssertEqual(midi.sent, sent + [[0x91, 62, 127], [0x81, 62, 0], [0x81, 60, 0]])
    }

    func testSpareLearnAndDelayedActionSurviveLockAndSameIDReplacementWithoutDoubleSend() throws {
        let timers = FakeTimers()
        let midi = FakeMIDI()
        let monitor = make(midi, Clock())
        let fixture = try makeControls(monitor, timers: timers)
        let controls = fixture.controls
        let shows = fixture.shows
        let macro = RigMacro(id: "spare", steps: [
            .hold("midi.2.note.60"), .delay(1), .send("midi.2.cc.61", value: 42)
        ])
        let spare = RigBinding(
            id: "spare", control: "midi.1.note.64", scope: .device, match: "launchpad", native: "macro:spare"
        )
        try shows.stage(bindings: [spare], macros: [macro], layout: nil)
        try shows.promote()
        midi.available = [pad]
        monitor.start()
        defer { monitor.stop() }
        XCTAssertTrue(monitor.select(.launchpad, source: pad))
        let stale = try XCTUnwrap(midi.live[pad.id])

        var learned: [String] = []
        controls.beginLearn { learned.append("\($0.role?.rawValue ?? ""):\($0.control)") }
        midi.press(pad.id)
        XCTAssertEqual(learned, ["launchpad:midi.1.note.64"])
        monitor.lock()
        midi.press(pad.id)
        midi.press(pad.id, 64, 0)
        timers.advance(2)
        XCTAssertTrue(midi.sent.isEmpty, "locking cannot turn a captured press into a performance press")

        midi.press(pad.id)
        XCTAssertEqual(midi.sent, [[0x91, 60, 127]])
        let returned = RigMIDISource(id: pad.id, name: pad.name, isOnline: true, connectionID: 1)
        midi.setSources([returned])
        stale(RigMIDIMessage(kind: .note, channel: 1, number: 64, value: 127))
        timers.advance(2, firingCancelled: true)
        let interrupted: [[UInt8]] = [[0x91, 60, 127], [0x81, 60, 0]]
        XCTAssertEqual(midi.sent, interrupted)
        XCTAssertEqual(status(monitor, "launchpad"), .pending)

        midi.press(pad.id)
        midi.press(pad.id)
        timers.advance(1)
        XCTAssertEqual(midi.sent, interrupted + [[0x91, 60, 127], [0xB1, 61, 42]])
        monitor.stop()
        XCTAssertEqual(midi.sent, interrupted + [[0x91, 60, 127], [0xB1, 61, 42], [0x81, 60, 0]])
    }

    private struct ControlsFixture {
        let controls: RigControls
        let workspace: RigWorkspace
        let shows: RigShows
    }

    private func makeControls(
        _ monitor: RigPreflightMonitor, timers: FakeTimers = FakeTimers()
    ) throws -> ControlsFixture {
        let suite = "RigPreflightMonitorTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let workspace = RigWorkspace(defaults: defaults)
        let shows = RigShows(store: ShowArchiveStore(directory: directory))
        shows.isLocked = { [weak monitor] in monitor?.locked == true }
        let controls = RigControls(schedule: timers.schedule)
        controls.attach(workspace: workspace, shows: shows, preflight: monitor)
        return ControlsFixture(controls: controls, workspace: workspace, shows: shows)
    }
}
