@testable import DJRig
import S8Views
import XCTest

@MainActor
final class RigControlsParameterTests: XCTestCase {
    private func makeWorkspace(library: RigCatalog = .empty) throws -> RigWorkspace {
        let name = "RigControlsParameterTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        let queues = RigQueues()
        for index in 0 ..< 5 {
            queues.add(trackID: nil, title: "Track \(index)", subtitle: "", to: .upNext)
        }
        return RigWorkspace(
            defaults: defaults,
            left: RigBrowser(queues: queues, linked: nil, loader: { library }),
            right: RigBrowser(queues: queues, linked: nil, loader: { library })
        )
    }

    private func attach(_ workspace: RigWorkspace, bindings: [RigBinding]) -> RigControls {
        let controls = RigControls(uptime: { 0 })
        controls.active = { RigControlsConfig(bindings: bindings) }
        controls.attach(workspace: workspace)
        return controls
    }

    private func parameter(_ control: String, midi: String? = nil) -> RigBinding {
        RigBinding(control: control, scope: .device, match: "*", native: "pageParameter", midi: midi)
    }

    func testLearnEditorAndJSONBindSignedWaveformZoomPerPanel() throws {
        let workspace = try makeWorkspace()
        workspace.pageLayout.deckMode = .waveform
        workspace.physical(3, on: .left)
        workspace.physical(4, on: .right)
        workspace.show(.deck, on: .left)
        workspace.show(.deck, on: .right)
        let controls = attach(workspace, bindings: [])
        var bindings: [RigBinding] = []
        for (side, slot) in [("left", 2), ("right", 4)] {
            var draft = AssignmentDraft()
            controls.beginLearn { draft.control = $0 }
            controls.handle("S8_CONTROL screen_encoder \(side) \(slot) -1")
            XCTAssertEqual(draft.control, "\(side).encoder.\(slot)")
            draft.scope = .page
            draft.match = "deck"
            let choices = AssignmentCatalog.nativeChoices(control: draft.control, macros: [], current: "")
            draft.native = try XCTUnwrap(choices.first { $0 == "pageParameter" })
            bindings = try AssignmentEdit.commit(draft, into: bindings, locked: false)
        }
        XCTAssertTrue(workspace.waveforms.zoomByDeck.isEmpty, "Learn consumes the turn")
        let json = try JSONEncoder().encode(bindings)
        let imported = try JSONDecoder().decode([RigBinding].self, from: json)
        try validateActions(bindings: imported, macros: [])
        controls.active = { RigControlsConfig(bindings: imported) }
        controls.handle("S8_CONTROL screen_encoder left 2 4")
        XCTAssertEqual(workspace.waveforms.zoomByDeck, [3: 4])
        controls.handle("S8_CONTROL screen_encoder right 4 -4")
        XCTAssertEqual(workspace.waveforms.zoomByDeck, [3: 4, 4: 16])
        controls.handle("S8_CONTROL screen_encoder left 2 -4")
        XCTAssertEqual(workspace.waveforms.zoomByDeck, [3: 8, 4: 16])
    }

    func testEditorHidesPageParameterForButtonsButKeepsInvalidDraftVisible() {
        let button = "left.button.2"
        let available = AssignmentCatalog.nativeChoices(control: button, macros: [], current: "")
        XCTAssertFalse(available.contains("pageParameter"))
        var draft = AssignmentDraft(parameter("left.encoder.1"))
        draft.control = button
        let choices = AssignmentCatalog.nativeChoices(control: button, macros: [], current: draft.native)
        XCTAssertTrue(choices.contains("pageParameter"))
        XCTAssertNotNil(draft.problem)
    }

    func testListDetentsStayLocalAndDoNotChangeBrowseOwnership() async throws {
        let library = catalog((0 ..< 5).map { track("\($0)", "Library \($0)") })
        let workspace = try makeWorkspace(library: library)
        workspace.browseRoute = .right
        workspace.show(.browser, on: .left)
        workspace.show(.upNext, on: .right)
        await workspace.browser(.left).settle()
        let controls = attach(workspace, bindings: [
            parameter("left.encoder.2", midi: "midi.1.cc.20"), parameter("right.encoder.1")
        ])
        var sent: [Int] = []
        controls.output = { _, value in sent.append(value) }
        let left = workspace.browser(.left)
        let right = workspace.browser(.right)
        controls.handle("S8_CONTROL screen_encoder left 2 2")
        XCTAssertEqual(left.list(for: .browser).selection, 0, "A partial turn sends MIDI but does not move the list")
        controls.handle("S8_CONTROL screen_encoder left 2 48")
        XCTAssertEqual(left.list(for: .browser).selection, 1)
        XCTAssertEqual(right.list(for: .upNext).selection, 0)
        XCTAssertEqual(sent, [66, 112], "The MIDI binding still receives the raw counts")
        controls.handle("S8_RIG browse left 1")
        XCTAssertEqual(left.list(for: .browser).selection, 1, "djay-owned Browse is not intercepted")
        controls.handle("S8_CONTROL screen_encoder right 1 100")
        XCTAssertEqual(right.list(for: .upNext).selection, 2, "The bound encoder must not also run the fallback")
        controls.handle("S8_CONTROL screen_encoder right 1 -50")
        XCTAssertEqual(right.list(for: .upNext).selection, 1)
        controls.handle("S8_RIG browse right 1")
        XCTAssertEqual(right.list(for: .upNext).selection, 2, "DJ Rig-owned Browse still works")
        XCTAssertEqual(left.list(for: .browser).selection, 1)
        XCTAssertEqual(workspace.browseRoute, .right)
    }

    func testDefaultListEncoderAccumulatesSignedCountsAndKeepsBrowseImmediate() throws {
        let workspace = try makeWorkspace()
        workspace.browseRoute = .left
        workspace.show(.upNext, on: .left)
        let controls = attach(workspace, bindings: [])
        func turn(_ delta: Int) {
            controls.handle("S8_CONTROL screen_encoder left 1 \(delta)")
        }

        let browser = workspace.browser(.left)
        for _ in 0 ..< 4 {
            turn(10)
            XCTAssertEqual(browser.list(for: .upNext).selection, 0)
        }
        turn(10)
        XCTAssertEqual(browser.list(for: .upNext).selection, 1)
        turn(110)
        XCTAssertEqual(browser.list(for: .upNext).selection, 3)
        turn(39)
        XCTAssertEqual(browser.list(for: .upNext).selection, 3)
        turn(1)
        XCTAssertEqual(browser.list(for: .upNext).selection, 4, "A fast turn keeps any unused counts")
        turn(49)
        turn(-1)
        XCTAssertEqual(browser.list(for: .upNext).selection, 4)
        turn(-49)
        XCTAssertEqual(browser.list(for: .upNext).selection, 3, "A reversal discards the clockwise remainder")
        controls.handle("S8_RIG browse left -1")
        XCTAssertEqual(browser.list(for: .upNext).selection, 2)
    }

    func testListEncoderRemainderDoesNotCrossControlContexts() throws {
        let workspace = try makeWorkspace()
        workspace.show(.upNext, on: .left)
        workspace.show(.upNext, on: .right)
        let controls = attach(workspace, bindings: [parameter("left.encoder.2")])
        let almost = "S8_CONTROL screen_encoder left 1 49"
        let last = "S8_CONTROL screen_encoder left 1 1"
        func startTurn() {
            controls.handle("S8_CONTROL screen_encoder left 4 1")
            controls.handle(almost)
        }

        let left = workspace.browser(.left)
        startTurn()
        controls.handle("S8_CONTROL screen_encoder right 1 1")
        controls.handle(last)
        XCTAssertEqual(left.list(for: .upNext).selection, 0, "Switching sides ends a turn")
        XCTAssertEqual(workspace.browser(.right).list(for: .upNext).selection, 0)
        startTurn()
        controls.handle("S8_CONTROL screen_encoder left 2 1")
        controls.handle(last)
        XCTAssertEqual(left.list(for: .upNext).selection, 0, "Switching encoders ends a turn")
        startTurn()
        workspace.show(.deck, on: .left)
        workspace.show(.upNext, on: .left)
        controls.handle(last)
        XCTAssertEqual(left.list(for: .upNext).selection, 0, "Leaving and returning to the same page ends a turn")
        startTurn()
        controls.bridgeDidStop()
        controls.handle(last)
        XCTAssertEqual(left.list(for: .upNext).selection, 0, "A new bridge must not complete an old bridge's turn")
        startTurn()
        controls.cancel()
        controls.resume()
        controls.handle(last)
        XCTAssertEqual(left.list(for: .upNext).selection, 0, "Cancelling control routing ends a turn")
        controls.handle(almost)
        XCTAssertEqual(left.list(for: .upNext).selection, 1, "The first turn in the new context still accumulates")
    }

    func testListEncoderRemainderExpiresAfterIdle() throws {
        let workspace = try makeWorkspace()
        workspace.show(.upNext, on: .left)
        var now: TimeInterval = 10
        let controls = RigControls(uptime: { now })
        controls.attach(workspace: workspace)
        let browser = workspace.browser(.left)

        controls.handle("S8_CONTROL screen_encoder left 1 49")
        now += 1
        controls.handle("S8_CONTROL screen_encoder left 1 1")
        XCTAssertEqual(browser.list(for: .upNext).selection, 0, "A new turn must not finish the old one")
        now += 0.01
        controls.handle("S8_CONTROL screen_encoder left 1 49")
        XCTAssertEqual(browser.list(for: .upNext).selection, 1)
    }

    func testAssignedMoveUsesListRowsAndDoesNotChangeButtonSteps() throws {
        let workspace = try makeWorkspace()
        workspace.show(.upNext, on: .left)
        let controls = attach(workspace, bindings: [
            RigBinding(control: "left.encoder.2", scope: .device, match: "*", native: "move"),
            RigBinding(control: "left.button.2", scope: .device, match: "*", native: "move")
        ])
        let browser = workspace.browser(.left)

        controls.handle("S8_CONTROL screen_encoder left 2 49")
        XCTAssertEqual(browser.list(for: .upNext).selection, 0)
        controls.handle("S8_CONTROL screen_encoder left 2 1")
        XCTAssertEqual(browser.list(for: .upNext).selection, 1)
        controls.handle("S8_CONTROL display_button left 2 down")
        XCTAssertEqual(browser.list(for: .upNext).selection, 2)
    }

    func testNoMovementOrOverlayWithoutASupportedPageParameter() throws {
        let workspace = try makeWorkspace()
        let controls = attach(workspace, bindings: [parameter("left.encoder.2"), parameter("right.encoder.2")])
        workspace.pageLayout.deckMode = .waveform
        workspace.physical(1, on: .left)
        workspace.physical(4, on: .right)
        workspace.show(.deck, on: .left)
        workspace.show(.coach, on: .right)
        controls.handle("S8_CONTROL screen_encoder left 2 4")
        controls.handle("S8_CONTROL screen_encoder right 2 -4")
        XCTAssertTrue(workspace.waveforms.zoomByDeck.isEmpty)
        XCTAssertEqual(workspace.page(.left), .deck)
        XCTAssertEqual(workspace.page(.right), .coach)
        workspace.show(.deck, on: .right)
        controls.handle("S8_CONTROL screen_encoder right 2 0")
        workspace.pageLayout.deckMode = .standard
        controls.handle("S8_CONTROL screen_encoder right 2 4")
        XCTAssertTrue(workspace.waveforms.zoomByDeck.isEmpty)
        workspace.show(.requests, on: .right)
        controls.handle("S8_CONTROL screen_encoder right 2 4")
        let empty = workspace.browser(.right).list(for: .requests)
        XCTAssertTrue(empty.rows.isEmpty)
        XCTAssertNil(empty.selection)
        XCTAssertEqual(workspace.page(.right), .requests)
    }
}
