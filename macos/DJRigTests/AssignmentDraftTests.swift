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
