@testable import DJRig
import S8Views
import XCTest

@MainActor
final class RigControlsOwnershipTests: RigPreflightTestCase {
    private let shared = "midi.1.note.64"
    private let leftDown = "S8_CONTROL display_button left 6 down"
    private let leftUp = "S8_CONTROL display_button left 6 up"
    private let rightDown = "S8_CONTROL display_button right 6 down"
    private var sent: [String] = []

    private struct TestRig {
        let controls: RigControls
        let workspace: RigWorkspace
        let timers: FakeTimers
    }

    private func makeRig() -> TestRig {
        let name = "RigControlsOwnershipTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        guard let defaults = UserDefaults(suiteName: name) else { preconditionFailure("No test domain") }
        let workspace = RigWorkspace(defaults: defaults)
        let timers = FakeTimers()
        let controls = RigControls(schedule: timers.schedule)
        controls.attach(workspace: workspace)
        sent = []
        controls.output = { [unowned self] address, value in sent.append("\(address)=\(value)") }
        return TestRig(controls: controls, workspace: workspace, timers: timers)
    }

    private func bind(_ control: String, native: String? = nil, midi: String? = nil) -> RigBinding {
        RigBinding(control: control, scope: .device, match: "*", native: native, midi: midi)
    }

    func testDefaultBrowseReleaseSurvivesAnAssignmentOnTheRevealedPage() {
        for side in [PanelSide.left, .right] {
            let rig = makeRig()
            let workspace = rig.workspace
            let controls = rig.controls
            let name = side.workspaceName
            workspace.browseRoute = side == .left ? .left : .right
            workspace.setLinked(true)
            workspace.overlay(.browser, on: side)
            workspace.overlay(.requests, on: side.workspaceOpposite)
            controls.active = {
                RigControlsConfig(bindings: [
                    RigBinding(control: "\(name).press", scope: .page, match: "deck", midi: self.shared)
                ])
            }
            controls.handle("S8_RIG press \(name) down")
            XCTAssertEqual(workspace.page(side), .deck)
            controls.handle("S8_RIG press \(name) down")
            controls.handle("S8_RIG press \(name) up")
            XCTAssertFalse(workspace.isPressed(side))
            XCTAssertTrue(sent.isEmpty, "The newly revealed assignment must wait for a new press")
            workspace.overlay(.browser, on: side)
            controls.handle("S8_RIG press \(name) down")
            XCTAssertNil(workspace.overlayPage(side), "The next press must still dismiss the overlay")
            controls.handle("S8_RIG press \(name) up")
            XCTAssertEqual(workspace.page(side.workspaceOpposite), .requests)
        }
    }

    func testDisplayHoldBelongsToItsOriginalPageThroughPinsSelectorsAndExpansion() {
        let rig = makeRig()
        let controls = rig.controls
        let workspace = rig.workspace
        let other = "midi.2.note.65"
        controls.active = {
            RigControlsConfig(bindings: [
                RigBinding(control: "left.button.6", scope: .page, match: "deck", midi: self.shared),
                RigBinding(control: "right.button.6", scope: .page, match: "deck", native: "macro:cue"),
                RigBinding(control: "left.button.6", scope: .page, match: "browser", native: "coach"),
                RigBinding(control: "right.button.6", scope: .page, match: "requests", native: "browser")
            ], macros: [RigMacro(id: "cue", steps: [.hold(other)])])
        }
        controls.handle(leftDown)
        controls.handle(rightDown)
        workspace.select(2, on: .right)
        workspace.setPagePinned(true, on: .right)
        workspace.overlay(.requests, on: .right)
        workspace.expand(from: .left)
        controls.handle("S8_RIG deck left 3")
        controls.handle("S8_RIG deck right 4")
        controls.handle(leftDown)
        controls.handle(leftUp)
        controls.handle(leftUp)
        XCTAssertEqual(sent, ["\(shared)=127", "\(other)=127", "\(shared)=0"])
        XCTAssertTrue(workspace.expanded)
        workspace.restore()
        controls.handle("S8_CONTROL display_button right 6 up")
        controls.handle("S8_CONTROL display_button right 6 up")
        XCTAssertEqual(sent, ["\(shared)=127", "\(other)=127", "\(shared)=0", "\(other)=0"])
        XCTAssertEqual(workspace.page(.right), .requests)
        XCTAssertEqual(workspace.deck(.left), 3)
        XCTAssertEqual(workspace.deck(.right), 2)
        workspace.close(.right)
        workspace.unpinDeck(on: .right)
        XCTAssertEqual(workspace.deck(.right), 4)
        XCTAssertEqual(workspace.pinnedPage(.right), .deck)
    }

    func testDefaultDisplayDownCannotRetriggerOrStealMIDIFocusOnRelease() {
        let rig = makeRig()
        let controls = rig.controls
        controls.active = {
            RigControlsConfig(bindings: [
                RigBinding(control: "left.button.6", scope: .page, match: "browser", midi: self.shared),
                RigBinding(control: "midi.1.note.5", scope: .page, match: "coach", midi: self.shared)
            ])
        }
        controls.handle(leftDown)
        XCTAssertEqual(rig.workspace.page(.left), .browser)
        controls.handle(leftDown)
        XCTAssertTrue(sent.isEmpty)
        controls.handle("S8_CONTROL display_button right 2 down")
        controls.handle(leftUp)
        controls.handleMIDI("midi.1.note.5", value: 100, role: .launchpad)
        XCTAssertEqual(sent, ["\(shared)=127"], "The right panel remains the active page for MIDI")
        controls.handleMIDI("midi.1.note.5", value: 0, role: .launchpad)
        XCTAssertEqual(sent, ["\(shared)=127", "\(shared)=0"])
    }

    func testDelayedCallWaitsForLivePageOnOriginPanelNotLastPanel() {
        let rig = makeRig()
        let controls = rig.controls
        let workspace = rig.workspace
        let timers = rig.timers
        let entry = RigMacro(id: "entry", steps: [.delay(0.1), .call("child")])
        let child = RigMacro(id: "child", steps: [
            .wait(RigCondition(fact: .page, value: RigPage.browser.rawValue), timeout: 1), .native("coach")
        ])
        controls.active = {
            RigControlsConfig(bindings: [self.bind("left.button.6", native: "macro:entry")], macros: [entry, child])
        }
        workspace.show(.coach, on: .left)
        controls.handle(leftDown)
        controls.handle(leftUp)
        controls.handle(rightDown)
        workspace.show(.browser, on: .right)
        controls.handleMIDI("midi.1.note.3", value: 127, role: .daw)
        timers.advance(0.3)
        XCTAssertEqual(workspace.page(.right), .browser, "the other panel must not satisfy the wait")
        workspace.show(.browser, on: .left)
        timers.advance(0.15)
        XCTAssertEqual(workspace.page(.left), .coach)
        XCTAssertEqual(workspace.page(.right), .browser, "the called native action stays on the initiating panel")
    }

    func testDepartureAndBridgeStopCancelOnlyTheirReleasedRunsAndTaps() {
        let rig = makeRig()
        let controls = rig.controls
        let timers = rig.timers
        let dawTap = "midi.1.note.70"
        let bridgeTap = "midi.1.note.71"
        let lost = "midi.1.cc.8"
        let surviving = "midi.1.cc.9"
        controls.active = {
            RigControlsConfig(bindings: [
                self.bind("left.button.6", native: "macro:bridge"),
                self.bind("midi.1.note.1", native: "macro:daw"),
                self.bind("midi.1.note.2", native: "macro:pad")
            ], macros: [
                RigMacro(id: "bridge", steps: [.send(bridgeTap, tap: 2), .delay(1), .send(lost)]),
                RigMacro(id: "daw", steps: [.send(dawTap, tap: 2)]),
                RigMacro(id: "pad", steps: [.delay(1.5), .send(surviving, value: 22)])
            ])
        }
        controls.handle(leftDown)
        controls.handle(leftUp)
        controls.handleMIDI("midi.1.note.1", value: 127, role: .daw)
        controls.handleMIDI("midi.1.note.1", value: 0, role: .daw)
        controls.handleMIDI("midi.1.note.2", value: 127, role: .launchpad)
        controls.handleMIDI("midi.1.note.2", value: 0, role: .launchpad)
        controls.depart(.daw)
        XCTAssertEqual(sent, ["\(bridgeTap)=127", "\(dawTap)=127", "\(dawTap)=0"])
        controls.bridgeDidStop()
        XCTAssertEqual(sent.last, "\(bridgeTap)=0")
        timers.advance(3, firingCancelled: true)
        XCTAssertEqual(sent, [
            "\(bridgeTap)=127", "\(dawTap)=127", "\(dawTap)=0", "\(bridgeTap)=0", "\(surviving)=22"
        ])
    }

    func testDirectHoldOneShotAndMacroTapShareOneNoteGate() {
        let rig = makeRig()
        let controls = rig.controls
        let timers = rig.timers
        controls.active = {
            RigControlsConfig(bindings: [
                self.bind("left.button.6", midi: self.shared),
                self.bind("right.button.6", native: "macro:tap"),
                self.bind("left.encoder.1", midi: self.shared)
            ], macros: [RigMacro(id: "tap", steps: [.send(self.shared, tap: 1)])])
        }
        controls.handle(leftDown)
        controls.handle(rightDown)
        controls.handle("S8_CONTROL screen_encoder left 1 2")
        controls.handle(leftUp)
        XCTAssertEqual(sent, ["\(shared)=127"], "the tap still owns the note when the direct hold is released")
        timers.advance(1)
        XCTAssertEqual(sent, ["\(shared)=127", "\(shared)=0"])
        controls.handle("S8_CONTROL screen_encoder left 1 2")
        XCTAssertEqual(sent, ["\(shared)=127", "\(shared)=0", "\(shared)=127", "\(shared)=0"])
    }

    func testDirectHoldOutlivesDepartingMacroHold() {
        let controls = makeRig().controls
        controls.active = {
            RigControlsConfig(bindings: [
                self.bind("left.button.6", midi: self.shared), self.bind("midi.1.note.1", native: "macro:hold")
            ], macros: [RigMacro(id: "hold", steps: [.hold(self.shared, value: 90)])])
        }
        controls.handleMIDI("midi.1.note.1", value: 127, role: .daw)
        controls.handle(leftDown)
        controls.depart(.daw)
        XCTAssertEqual(sent, ["\(shared)=90"])
        controls.handle(leftUp)
        XCTAssertEqual(sent, ["\(shared)=90", "\(shared)=0"])
    }
}

extension RigControlsOwnershipTests {
    func testReconnectedInputCannotReleaseAnotherOwnerOrItsNewPageBinding() throws {
        let rig = makeRig()
        let controls = rig.controls
        let workspace = rig.workspace
        let midi = FakeMIDI()
        let monitor = make(midi, Clock())
        let shows = RigShows(store: ShowArchiveStore(directory: directory))
        controls.attach(workspace: workspace, shows: shows, preflight: monitor)
        controls.output = nil
        controls.active = {
            RigControlsConfig(bindings: [
                self.bind("left.button.6", midi: self.shared),
                self.bind("midi.1.note.65", midi: self.shared),
                RigBinding(control: self.shared, scope: .page, match: "deck", midi: self.shared),
                RigBinding(control: self.shared, scope: .page, match: "browser", midi: "midi.2.note.70")
            ])
        }
        midi.available = [pad, daw]
        monitor.start()
        defer { monitor.stop() }
        monitor.select(.launchpad, source: pad)
        monitor.select(.daw, source: daw)
        let stale = try XCTUnwrap(midi.live[pad.id])
        monitor.lock()
        controls.handle(leftDown)
        midi.press(daw.id, 65)
        midi.press(pad.id)
        controls.handle("S8_RIG deck right 4")
        controls.handle("S8_RIG deck left 3")
        workspace.overlay(.requests, on: .right)
        workspace.overlay(.browser, on: .left)
        let returned = RigMIDISource(id: pad.id, name: pad.name, isOnline: true, connectionID: 1)
        midi.setSources([returned, daw])

        stale(RigMIDIMessage(kind: .note, channel: 1, number: 64, value: 127))
        let sharedOn: [[UInt8]] = [[0x90, 64, 127]]
        XCTAssertEqual(midi.sent, sharedOn, "the other holds survive, and the old press cannot use the new page")
        midi.press(pad.id)
        let browseHeld = sharedOn + [[0x91, 70, 127]]
        stale(RigMIDIMessage(kind: .note, channel: 1, number: 64, value: 0))
        XCTAssertEqual(midi.sent, browseHeld, "the old release cannot end the new connection's hold")

        workspace.close(.left)
        midi.press(pad.id, 64, 0)
        midi.press(pad.id, 64, 0)
        midi.press(daw.id, 65, 0)
        XCTAssertEqual(midi.sent, browseHeld + [[0x81, 70, 0]])
        controls.handle(leftUp)
        XCTAssertEqual(midi.sent, browseHeld + [[0x81, 70, 0], [0x80, 64, 0]])
        XCTAssertEqual(workspace.deck(.left), 3)
        XCTAssertEqual(workspace.deck(.right), 4)
        XCTAssertEqual(workspace.page(.right), .requests)
    }

    func testLockCancelsArmedLearnBeforeTheFirstPerformancePress() {
        let rig = makeRig()
        let controls = rig.controls
        let workspace = rig.workspace
        let preflight = RigPreflightMonitor(backend: InertMIDIBackend(), store: nil)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let shows = RigShows(store: ShowArchiveStore(directory: folder))
        controls.attach(workspace: workspace, shows: shows, preflight: preflight)
        let held = "midi.1.note.65"
        controls.active = {
            RigControlsConfig(bindings: [
                self.bind("left.button.6", midi: self.shared), self.bind("right.button.6", midi: held)
            ])
        }
        controls.handle(rightDown)
        var captures: [String] = []
        controls.beginLearn { captures.append($0.control) }
        XCTAssertTrue(controls.learning)
        preflight.lock()
        XCTAssertFalse(controls.learning)
        XCTAssertEqual(sent, ["\(held)=127"], "lock must not release performance holds")
        controls.beginLearn { captures.append($0.control) }
        controls.handle(leftDown)
        controls.handle(leftUp)
        controls.handle("S8_CONTROL display_button right 6 up")
        XCTAssertEqual(captures, [])
        let performance = ["\(held)=127", "\(shared)=127", "\(shared)=0", "\(held)=0"]
        XCTAssertEqual(sent, performance)
        preflight.unlock()
        controls.beginLearn { captures.append($0.control) }
        controls.handle(leftDown)
        XCTAssertEqual(captures, ["left.button.6"])
        XCTAssertEqual(sent, performance)
    }
}
