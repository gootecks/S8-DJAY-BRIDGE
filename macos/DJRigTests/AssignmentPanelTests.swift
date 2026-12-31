@testable import DJRig
import S8Views
import XCTest

@MainActor
final class AssignmentPanelTests: XCTestCase {
    private func makeEditor() throws -> AssignmentModel {
        let name = "AssignmentPanelTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        addTeardownBlock {
            UserDefaults.standard.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: directory)
        }
        let workspace = RigWorkspace(defaults: defaults)
        let shows = RigShows(store: ShowArchiveStore(directory: directory))
        let preflight = RigPreflightMonitor(backend: InertMIDIBackend(), store: nil)
        shows.isLocked = { preflight.locked }
        let controls = RigControls()
        controls.attach(workspace: workspace, shows: shows, preflight: preflight)
        return AssignmentModel(controls: controls, shows: shows, preflight: preflight, workspace: workspace)
    }

    private func press(_ slot: Int, on side: PanelSide, editor: AssignmentModel) {
        let line = "S8_CONTROL display_button \(side.workspaceName) \(slot)"
        editor.controls.handle("\(line) down")
        editor.controls.handle("\(line) up")
    }

    func testDisplayButtonDefaultsFollowThePanelPage() {
        XCTAssertEqual(AssignmentCatalog.displayButtonDefaultLabel(2, on: .audience), "Arm / Stop")
        XCTAssertEqual(AssignmentCatalog.displayButtonDefaultLabel(3, on: .audience), "Blackout / Resume")
        for page in RigPage.allCases where page != .audience {
            XCTAssertEqual(AssignmentCatalog.displayButtonDefaultLabel(2, on: page), "Coach", page.rawValue)
            XCTAssertEqual(AssignmentCatalog.displayButtonDefaultLabel(3, on: page), "Deck", page.rawValue)
        }
        XCTAssertNil(AssignmentCatalog.displayButtonDefaultLabel(1, on: .audience))
        XCTAssertNil(AssignmentCatalog.displayButtonDefaultLabel(4, on: .audience))
        XCTAssertEqual(AssignmentCatalog.displayButtonDefaultLabel(5, on: .audience), "Previous page")
        XCTAssertEqual(AssignmentCatalog.displayButtonDefaultLabel(6, on: .audience), "Browse")
        XCTAssertEqual(AssignmentCatalog.displayButtonDefaultLabel(7, on: .audience), "Up Next")
        XCTAssertEqual(AssignmentCatalog.displayButtonDefaultLabel(8, on: .audience), "Next page")
    }

    func testButtonOverrideUsesActualPageAndRequiresPromotion() throws {
        let editor = try makeEditor()
        editor.workspace.show(.requests, on: .right)
        editor.editDisplayButton(2, on: .right)
        XCTAssertEqual(editor.draft?.match, "requests", "a remembered page is still the current page")
        XCTAssertEqual(editor.draft?.native, "coach", "the original action is the physical default")
        XCTAssertTrue(editor.hasUnstagedWork, "navigation must protect an open draft before Save")
        editor.draft?.native = "parkingLot"
        editor.saveDraft()
        XCTAssertTrue(editor.dirty)
        press(2, on: .right, editor: editor)
        XCTAssertEqual(editor.workspace.page(.right), .coach, "a saved draft does not change live events")

        editor.stage()
        XCTAssertFalse(editor.hasUnstagedWork, "staging keeps edits when the operator leaves Assignments")
        editor.workspace.show(.requests, on: .right)
        press(2, on: .right, editor: editor)
        XCTAssertEqual(editor.workspace.page(.right), .coach, "staging does not affect the live show")
        try editor.shows.promote()
        editor.workspace.show(.requests, on: .right)
        press(2, on: .right, editor: editor)
        XCTAssertEqual(editor.workspace.page(.right), .parkingLot)
        XCTAssertEqual(editor.workspace.page(.left), .deck)
        press(2, on: .right, editor: editor)
        XCTAssertEqual(editor.workspace.page(.right), .coach, "other pages still use the physical default")
    }

    func testScopedEditingAndResetCannotChangeOtherBindings() throws {
        let editor = try makeEditor()
        editor.editDisplayButton(2, on: .right)
        editor.draft?.native = "requests"
        editor.saveDraft()
        let pageOverride = try XCTUnwrap(editor.pending.first)
        editor.editDisplayButton(2, on: .right)
        editor.setScope(.device)
        editor.draft?.native = "parkingLot"
        editor.saveDraft()
        let deviceOverride = try XCTUnwrap(editor.pending.last)

        editor.editDisplayButton(2, on: .left, binding: pageOverride)
        XCTAssertNil(editor.draft, "a different panel may not edit the binding")
        editor.editDisplayButton(2, on: .right, binding: pageOverride)
        editor.learn()
        XCTAssertFalse(editor.controls.learning, "Learn cannot retarget a panel draft")
        editor.setControl("left.button.2")
        XCTAssertEqual(editor.draft?.control, "right.button.2")
        editor.draft?.native = "queue"
        editor.saveDraft()
        XCTAssertEqual(editor.pending.first?.id, pageOverride.id)
        editor.stage()
        try editor.shows.promote()
        press(2, on: .right, editor: editor)
        XCTAssertEqual(editor.workspace.page(.right), .nextUp, "the page override wins over device scope")

        let edited = try XCTUnwrap(editor.pending.first)
        editor.preflight.lock()
        editor.remove(edited)
        XCTAssertEqual(editor.pending.count, 2, "Performance Lock refuses reset")
        editor.editDisplayButton(2, on: .right, binding: edited)
        XCTAssertNil(editor.draft, "Performance Lock refuses editing")
        editor.preflight.unlock()
        editor.remove(edited)
        XCTAssertEqual(editor.pending, [deviceOverride], "Reset removes only the chosen scope")
        editor.stage()
        try editor.shows.promote()
        editor.workspace.show(.deck, on: .right)
        press(2, on: .right, editor: editor)
        XCTAssertEqual(editor.workspace.page(.right), .parkingLot, "the remaining device override still applies")

        editor.remove(deviceOverride)
        editor.stage()
        try editor.shows.promote()
        editor.workspace.show(.requests, on: .right)
        press(2, on: .right, editor: editor)
        XCTAssertEqual(editor.workspace.page(.right), .coach, "resetting the final override restores the default")
    }

    func testCustomizingAnInheritedButtonKeepsItsScopeAndResetRestoresTheInheritedAction() throws {
        let editor = try makeEditor()
        let inherited = RigBinding(
            id: "panel", control: "left.button.3", scope: .page, match: "deck", native: "coach"
        )
        let base = ShowDocument(bindings: [inherited])
        let layered = ShowDocument(base: [base])
        _ = try editor.shows.importPackage(data: ShowArchive.encode(layered))
        try editor.shows.promote()

        editor.editDisplayButton(3, on: .left, binding: inherited)
        editor.draft?.native = "queue"
        editor.saveDraft()
        let override = try XCTUnwrap(editor.pending.first)
        XCTAssertEqual(override.id, inherited.id)
        XCTAssertEqual(override.scope, .page)
        XCTAssertEqual(override.match, "deck")
        editor.stage()
        try editor.shows.promote()
        press(3, on: .left, editor: editor)
        XCTAssertEqual(editor.workspace.page(.left), .nextUp)

        editor.remove(override)
        editor.stage()
        try editor.shows.promote()
        editor.workspace.show(.deck, on: .left)
        press(3, on: .left, editor: editor)
        XCTAssertEqual(editor.workspace.page(.left), .coach)
    }

    func testLearnPicksTheApplicableScopeWithoutCapturingReservedButtons() throws {
        let editor = try makeEditor()
        for slot in [1, 4] {
            editor.editDisplayButton(slot, on: .left)
            XCTAssertNil(editor.draft)
        }
        for page in [RigPage.browser, .requests] {
            editor.workspace.show(page, on: .right)
            editor.editDisplayButton(2, on: .right)
            editor.draft?.native = "queue"
            editor.saveDraft()
        }
        editor.learn()
        press(1, on: .right, editor: editor)
        press(4, on: .right, editor: editor)
        XCTAssertTrue(editor.controls.learning, "NI presses never reach Learn")
        press(2, on: .right, editor: editor)
        XCTAssertFalse(editor.controls.learning)
        XCTAssertEqual(editor.draft?.id, editor.pending.last?.id)
        XCTAssertEqual(editor.draft?.match, "requests")
        XCTAssertEqual(editor.workspace.page(.right), .requests, "Learn consumes the press")
    }

    func testLearnKeepsMatchingLaunchpadAndDAWNotesSeparateAfterPromotion() throws {
        let editor = try makeEditor()
        let address = "midi.1.note.64"
        func tap(_ role: RigEndpointRole) {
            editor.controls.handleMIDI(address, value: 127, role: role)
            editor.controls.handleMIDI(address, value: 0, role: role)
        }
        for (role, action) in [(RigEndpointRole.daw, "coach"), (.launchpad, "requests")] {
            editor.learn()
            tap(role)
            XCTAssertNil(editor.draft?.id)
            XCTAssertEqual(editor.draft?.scope, .device)
            XCTAssertEqual(editor.draft?.match, role.rawValue)
            editor.draft?.native = action
            editor.saveDraft()
        }
        editor.stage()
        try editor.shows.promote()
        editor.learn()
        tap(.launchpad)
        XCTAssertEqual(editor.draft?.native, "requests")
        XCTAssertEqual(editor.workspace.page(.left), .deck)
        editor.cancelDraft()
        tap(.daw)
        XCTAssertEqual(editor.workspace.page(.left), .coach)
        tap(.launchpad)
        XCTAssertEqual(editor.workspace.page(.left), .requests)
    }

    private struct ButtonCase {
        let slot: Int
        let action: String
        let page: RigPage
        var source: RigPage?
    }

    func testPromotedAssignmentsDeliverEveryDirectPageAndBothArrowsOnEitherSide() throws {
        let editor = try makeEditor()
        let cases: [ButtonCase] = [
            ButtonCase(slot: 2, action: "deck", page: .deck),
            ButtonCase(slot: 3, action: "coach", page: .coach),
            ButtonCase(slot: 5, action: "requests", page: .requests),
            ButtonCase(slot: 6, action: "parkingLot", page: .parkingLot),
            ButtonCase(slot: 7, action: "queue", page: .nextUp),
            ButtonCase(slot: 8, action: "browser", page: .browser),
            ButtonCase(slot: 2, action: "upNext", page: .upNext, source: .parkingLot),
            ButtonCase(slot: 3, action: "previousPage", page: .audience, source: .coach),
            ButtonCase(slot: 6, action: "nextPage", page: .coach, source: .nextUp),
            ButtonCase(slot: 8, action: "audience", page: .audience, source: .requests)
        ]
        for side in [PanelSide.left, .right] {
            for item in cases {
                if let source = item.source {
                    editor.workspace.show(source, on: side)
                }
                editor.editDisplayButton(item.slot, on: side)
                if item.source == nil {
                    editor.setScope(.device)
                }
                editor.draft?.native = item.action
                editor.saveDraft()
            }
        }
        editor.stage()
        try editor.shows.promote()
        for side in [PanelSide.left, .right] {
            let other = side.workspaceOpposite
            editor.workspace.show(.upNext, on: other)
            for item in cases {
                editor.workspace.show(item.source ?? (item.page == .deck ? .coach : .deck), on: side)
                press(item.slot, on: side, editor: editor)
                XCTAssertEqual(editor.workspace.page(side), item.page, "\(side), \(item.action)")
                XCTAssertEqual(editor.workspace.page(other), .upNext, "\(item.action) changed the wrong display")
            }
        }
    }
}
