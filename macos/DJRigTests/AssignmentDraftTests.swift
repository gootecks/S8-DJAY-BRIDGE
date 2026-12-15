@testable import DJRig
import XCTest

final class AssignmentDraftTests: XCTestCase {
    private func draft(control: String = "left.button.2", native: String = "coach") -> AssignmentDraft {
        var draft = AssignmentDraft()
        draft.control = control
        draft.scope = .device
        draft.native = native
        return draft
    }

    func testEditPreservesExplicitRole() throws {
        var assignment = draft(control: "midi.1.note.36")
        assignment.match = "launchpad"
        let binding = try XCTUnwrap(AssignmentEdit.commit(assignment, into: [], locked: false).first)
        XCTAssertEqual(AssignmentDraft(binding).binding().match, "launchpad")
    }

    func testBlankDeviceMatchAppliesToAllInputs() throws {
        let list = try AssignmentEdit.commit(draft(), into: [], locked: false)
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(list[0].match, "*")
        XCTAssertEqual(list[0].native, "coach")
    }

    func testEditKeepsIdAndPosition() throws {
        let first = try AssignmentEdit.commit(draft(), into: [], locked: false)
        let second = try AssignmentEdit.commit(draft(control: "left.button.3"), into: first, locked: false)
        var edit = AssignmentDraft(second[0])
        edit.native = "browser"
        let result = try AssignmentEdit.commit(edit, into: second, locked: false)
        XCTAssertEqual(result.map(\.id), second.map(\.id))
        XCTAssertEqual(result[0].native, "browser")
    }

    func testEditingPreservesCustomNativeAndMidiText() {
        let binding = RigBinding(
            control: "left.button.2", scope: .device, match: "*", native: "macro:Mix", midi: "midi.2.cc.7"
        )
        XCTAssertEqual(AssignmentDraft(binding).binding(), binding)
    }

    func testDuplicateControlScopeMatchIsRefused() throws {
        let list = try AssignmentEdit.commit(draft(), into: [], locked: false)
        XCTAssertThrowsError(try AssignmentEdit.commit(draft(native: "close"), into: list, locked: false)) {
            XCTAssertEqual($0 as? AssignmentError, .conflict("left.button.2"))
        }
    }

    func testLockedRefusesEveryMutation() throws {
        XCTAssertThrowsError(try AssignmentEdit.commit(draft(), into: [], locked: true))
        let list = try AssignmentEdit.commit(draft(), into: [], locked: false)
        XCTAssertThrowsError(try AssignmentEdit.remove(id: list[0].id, from: list, locked: true))
    }

    func testRemoveAndUnknown() throws {
        let list = try AssignmentEdit.commit(draft(), into: [], locked: false)
        XCTAssertTrue(try AssignmentEdit.remove(id: list[0].id, from: list, locked: false).isEmpty)
        XCTAssertThrowsError(try AssignmentEdit.remove(id: "nope", from: list, locked: false))
    }

    func testNeedsControlAndAction() {
        XCTAssertThrowsError(try AssignmentEdit.commit(AssignmentDraft(), into: [], locked: false))
        XCTAssertThrowsError(try AssignmentEdit.commit(draft(native: ""), into: [], locked: false))
    }

    func testProtectedSelectorNeedsExplicitOverride() throws {
        var protected = draft(control: "left.deck")
        XCTAssertTrue(protected.requiresOverride)
        XCTAssertNotNil(protected.problem)
        XCTAssertThrowsError(try AssignmentEdit.commit(protected, into: [], locked: false))
        protected.protectedOverride = true
        XCTAssertNil(protected.problem)
        XCTAssertEqual(try AssignmentEdit.commit(protected, into: [], locked: false).count, 1)
    }

    func testReservedButtonsCannotBeAssignedEvenWithProtectedOverride() {
        for control in ["left.button.1", "left.button.4", "right.button.1", "right.button.4"] {
            var reserved = draft(control: control)
            reserved.protectedOverride = true
            XCTAssertNotNil(reserved.problem)
            XCTAssertThrowsError(try AssignmentEdit.commit(reserved, into: [], locked: false)) {
                XCTAssertEqual($0 as? AssignmentError, .reservedButton)
            }
        }
    }

    func testMidiAddressRoundTripAndBounds() {
        XCTAssertEqual(AssignmentMidi("midi.16.cc.127")?.text, "midi.16.cc.127")
        XCTAssertNil(AssignmentMidi("midi.0.note.1"))
        XCTAssertNil(AssignmentMidi("midi.1.note.128"))
        XCTAssertEqual(AssignmentMidi(channel: 99, kind: .controller, number: -3).text, "midi.16.cc.0")
    }
}

@MainActor
final class LaunchpadAssignmentTests: RigPreflightTestCase {
    func testLearnedRoleAndPagePrioritySurvivePackageAndReopenedEditor() throws {
        let midi = FakeMIDI()
        let monitor = make(midi, Clock())
        let editor = try makeEditor(monitor, folder: "author")
        let control = "midi.1.note.64"
        let dawBinding = RigBinding(id: "daw", control: control, scope: .device, match: "daw", midi: "midi.2.note.61")
        let pageBinding = RigBinding(
            id: "page", control: control, scope: .page, match: "requests", native: "parkingLot", midi: "midi.2.note.62"
        )
        try editor.shows.stage(bindings: [dawBinding, pageBinding], macros: [], layout: nil)
        try editor.shows.promote()
        midi.available = [pad, daw]
        monitor.start()
        defer { monitor.stop() }
        XCTAssertTrue(monitor.select(.launchpad, source: pad))
        XCTAssertTrue(monitor.select(.daw, source: daw))

        editor.workspace.show(.deck, on: .left)
        editor.workspace.show(.requests, on: .right)
        editor.learn()
        tap(pad, midi: midi)
        XCTAssertEqual(editor.draft?.control, control)
        XCTAssertEqual(editor.draft?.scope, .device)
        XCTAssertEqual(editor.draft?.match, "launchpad")
        XCTAssertEqual(editor.workspace.page(.right), .requests, "Learn must not trigger a matching page action")
        XCTAssertTrue(midi.sent.isEmpty)
        editor.draft?.native = "coach"
        editor.draft?.midi = "midi.2.note.60"
        editor.saveDraft()
        XCTAssertNil(editor.draft, editor.message ?? "The learned draft was not saved.")
        let learned = try XCTUnwrap(editor.pending.last, editor.message ?? "")
        let expected = [dawBinding, pageBinding, learned]
        editor.stage()
        XCTAssertTrue(editor.staged, editor.message ?? "")
        XCTAssertEqual(editor.shows.staged?.bindings, expected)
        try editor.shows.promote()
        XCTAssertEqual(editor.shows.active.bindings, expected)
        assertDeviceActions(editor, midi: midi)

        let package = directory.appendingPathComponent("Launchpad.djrig")
        try editor.shows.exportPackage(to: package)
        let imported = try makeEditor(monitor, folder: "imported")
        let report = try imported.shows.importPackage(from: package)
        XCTAssertEqual(report.document.bindings, expected)
        XCTAssertTrue(report.unresolvedEquipment.isEmpty)
        try imported.shows.promote()

        let reopened = try makeEditor(monitor, folder: "imported")
        try reopened.edit(XCTUnwrap(reopened.pending.last))
        XCTAssertEqual(reopened.draft?.binding(), learned)
        reopened.cancelDraft()
        assertDeviceActions(reopened, midi: midi)
        assertPagePriority(reopened, binding: pageBinding, midi: midi)
    }

    func testLearnConsumesOnlyOneAbsoluteCCAndZeroChangesOnlyTheLevel() throws {
        let midi = FakeMIDI()
        let monitor = make(midi, Clock())
        let editor = try makeEditor(monitor, folder: "cc-show")
        let binding = RigBinding(
            control: "midi.1.cc.7", scope: .device, match: "launchpad", native: "coach", midi: "midi.2.cc.11"
        )
        try editor.shows.stage(bindings: [binding], macros: [], layout: nil)
        try editor.shows.promote()
        midi.available = [pad]
        monitor.start()
        defer { monitor.stop() }
        XCTAssertTrue(monitor.select(.launchpad, source: pad))
        let receive = try XCTUnwrap(midi.live[pad.id])

        editor.learn()
        receive(RigMIDIMessage(kind: .controller, channel: 1, number: 7, value: 0))
        XCTAssertTrue(editor.controls.learning, "zero does not trigger Learn")
        XCTAssertNil(editor.draft)
        XCTAssertEqual(midi.sent, [[0xB1, 11, 0]], "zero still reaches the live MIDI output")
        midi.sent = []

        receive(RigMIDIMessage(kind: .controller, channel: 1, number: 7, value: 100))
        XCTAssertEqual(editor.draft?.id, binding.id)
        XCTAssertFalse(editor.controls.learning)
        XCTAssertTrue(midi.sent.isEmpty)
        editor.cancelDraft()
        receive(RigMIDIMessage(kind: .controller, channel: 1, number: 7, value: 65))
        XCTAssertEqual(editor.workspace.page(.left), .coach, "a CC does not wait for a release after Learn")

        editor.workspace.show(.deck, on: .left)
        receive(RigMIDIMessage(kind: .controller, channel: 1, number: 7, value: 0))
        XCTAssertEqual(editor.workspace.page(.left), .deck, "zero is not a trigger for the native action")
        XCTAssertEqual(midi.sent, [[0xB1, 11, 65], [0xB1, 11, 0]])
    }

    private func makeEditor(_ monitor: RigPreflightMonitor, folder: String) throws -> AssignmentModel {
        let suite = "LaunchpadAssignmentTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let workspace = RigWorkspace(defaults: defaults)
        let shows = RigShows(store: ShowArchiveStore(directory: directory.appendingPathComponent(folder)))
        let controls = RigControls()
        controls.attach(workspace: workspace, shows: shows, preflight: monitor)
        return AssignmentModel(controls: controls, shows: shows, preflight: monitor, workspace: workspace)
    }

    private func tap(_ source: RigMIDISource, midi: FakeMIDI) {
        midi.press(source.id)
        midi.press(source.id)
        midi.press(source.id, 64, 0)
        midi.press(source.id, 64, 0)
    }

    private func assertPagePriority(_ editor: AssignmentModel, binding: RigBinding, midi: FakeMIDI) {
        editor.workspace.show(.requests, on: .right)
        editor.controls.handle("S8_CONTROL screen_encoder right 2 1")
        midi.sent = []
        editor.learn()
        tap(pad, midi: midi)
        XCTAssertEqual(editor.draft?.binding(), binding, "Learn and playback use the same higher-priority page")
        XCTAssertTrue(midi.sent.isEmpty)
        editor.cancelDraft()
        tap(pad, midi: midi)
        XCTAssertEqual(editor.workspace.page(.right), .parkingLot)
        XCTAssertEqual(midi.sent, [[0x91, 62, 127], [0x81, 62, 0]])
    }

    private func assertDeviceActions(_ editor: AssignmentModel, midi: FakeMIDI) {
        editor.workspace.show(.deck, on: .left)
        editor.workspace.show(.deck, on: .right)
        midi.sent = []
        tap(pad, midi: midi)
        XCTAssertEqual(editor.workspace.page(.left), .coach)
        XCTAssertEqual(editor.workspace.page(.right), .coach, "external MIDI has no panel; native action runs on both")
        tap(daw, midi: midi)
        XCTAssertEqual(midi.sent, [[0x91, 60, 127], [0x81, 60, 0], [0x91, 61, 127], [0x81, 61, 0]])
    }
}
