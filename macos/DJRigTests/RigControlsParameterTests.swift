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
        let controls = RigControls()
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
        XCTAssertEqual(left.list(for: .browser).selection, 2)
        XCTAssertEqual(right.list(for: .upNext).selection, 0)
        XCTAssertEqual(sent, [66])
        controls.handle("S8_RIG browse left 1")
        XCTAssertEqual(left.list(for: .browser).selection, 2, "djay-owned Browse is not intercepted")
        controls.handle("S8_CONTROL screen_encoder right 1 3")
        XCTAssertEqual(right.list(for: .upNext).selection, 3, "the bound encoder must not also run the fallback")
        controls.handle("S8_CONTROL screen_encoder right 1 -2")
        controls.handle("S8_RIG browse right 1")
        XCTAssertEqual(right.list(for: .upNext).selection, 2, "DJ Rig-owned Browse still works")
        XCTAssertEqual(left.list(for: .browser).selection, 2)
        XCTAssertEqual(workspace.browseRoute, .right)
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
