@testable import DJRig
import Foundation
import S8Views
import XCTest

@MainActor
final class RigRoutedPanelTests: XCTestCase {
    func testRightPressReturnsOrdinaryUnpinnedBrowseToDeck() async throws {
        let (controls, workspace) = try await makeControls(.right)
        controls.handle("S8_CONTROL display_button left 2 down")
        controls.handle("S8_CONTROL display_button left 2 up")
        XCTAssertEqual(workspace.page(.left), .coach)
        let deck = try records(workspace, named: "right-base-deck")
        controls.handle("S8_CONTROL display_button right 6 down")
        controls.handle("S8_CONTROL display_button right 6 up")
        XCTAssertEqual(workspace.basePage(.right), .browser)
        XCTAssertNil(workspace.overlayPage(.right))
        XCTAssertNil(workspace.pinnedPage(.right))
        let browse = try records(workspace, named: "right-base-browse")
        XCTAssertNotEqual(browse[.right], deck[.right])
        XCTAssertEqual(browse[.left], deck[.left])

        pressBrowse(.right, through: controls)
        let returned = try records(workspace, named: "right-base-returned")
        XCTAssertEqual(returned, deck)
    }

    func testLeftTurnOpensAnOverlayAndLeftPressClosesIt() async throws {
        let (controls, workspace) = try await makeControls(.left)
        let deck = try records(workspace, named: "left-overlay-deck")
        controls.handle("S8_RIG browse left 1")
        XCTAssertEqual(workspace.basePage(.left), .deck)
        XCTAssertEqual(workspace.overlayPage(.left), .browser)
        let browse = try records(workspace, named: "left-overlay-browse")
        XCTAssertNotEqual(browse[.left], deck[.left])
        XCTAssertEqual(browse[.right], deck[.right])

        pressBrowse(.left, through: controls)
        XCTAssertNil(workspace.overlayPage(.left))
        let returned = try records(workspace, named: "left-overlay-closed")
        XCTAssertEqual(returned, deck)
    }

    func testOnlyOwnedPressRestoresExpansionAndPreservesPins() async throws {
        let (controls, workspace) = try await makeControls(.right)
        controls.handle("S8_CONTROL display_button right 6 down")
        controls.handle("S8_CONTROL display_button right 6 up")
        workspace.setPagePinned(true, on: .left)
        workspace.setPagePinned(true, on: .right)
        workspace.select(2, on: .right)
        controls.handle("S8_RIG deck right 4")
        let normal = try records(workspace, named: "right-expansion-normal")
        workspace.expand(from: .right)
        let expanded = try records(workspace, named: "right-expansion-both")
        XCTAssertNotEqual(expanded[.left], normal[.left])
        XCTAssertEqual(expanded[.right], normal[.right])

        // A non-owned event must not dismiss the shared expansion, even if delivered to the Swift router.
        pressBrowse(.left, through: controls)
        XCTAssertTrue(workspace.expanded)
        pressBrowse(.right, through: controls)
        XCTAssertFalse(workspace.expanded)
        let restored = try records(workspace, named: "right-expansion-restored")
        XCTAssertEqual(restored, normal)

        pressBrowse(.right, through: controls)
        XCTAssertEqual(workspace.page(.right), .browser)
        XCTAssertEqual(workspace.pinnedPage(.right), .browser)
        XCTAssertEqual(workspace.pinnedPage(.left), .deck)
        XCTAssertEqual(workspace.pinnedDeck(.right), 2)
        XCTAssertEqual(workspace.deck(.right), 2)
    }

    private func makeControls(_ route: RigBrowseRoute) async throws -> (RigControls, RigWorkspace) {
        let domain = "RigRoutedPanelTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: domain) }
        let tracks = ["First recording", "Second recording"].map { title in
            BrowserTrack(id: title, title: title, artist: "Fixture", genre: "", bpm: nil, key: nil)
        }
        let catalog = RigCatalog(tracks: RigCatalog.entries(tracks), playlists: [], history: [], historyMissing: 0)
        let queues = RigQueues()
        let left = RigBrowser(queues: queues, linked: nil, loader: { catalog })
        let right = RigBrowser(queues: queues, linked: nil, loader: { catalog })
        left.open()
        right.open()
        await left.settle()
        await right.settle()
        let workspace = RigWorkspace(defaults: defaults, left: left, right: right)
        workspace.browseRoute = route
        let controls = RigControls()
        controls.attach(workspace: workspace)
        controls.output = { address, value in XCTFail("Unexpected MIDI output: \(address) \(value)") }
        return (controls, workspace)
    }

    private func pressBrowse(_ side: PanelSide, through controls: RigControls) {
        controls.handle("S8_RIG press \(side.workspaceName) down")
        controls.handle("S8_RIG press \(side.workspaceName) up")
    }

    private func records(_ workspace: RigWorkspace, named step: String) throws -> [PanelSide: String] {
        let decks = [
            1: DeckSnapshot(deck: 1, title: "Left deck", artist: "Fixture", elapsed: 12, duration: 180),
            2: DeckSnapshot(deck: 2, title: "Right deck", artist: "Fixture", elapsed: 32, duration: 200)
        ]
        let frames = try capture((
            left: workspace.input(.left, decks: decks),
            right: workspace.input(.right, decks: decks)
        ))
        if let path = ProcessInfo.processInfo.environment["RIG_ROUTED_PANEL_CAPTURE_OUTPUT"], !path.isEmpty {
            let folder = URL(fileURLWithPath: path, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (side, frame) in frames {
                let destination = folder.appendingPathComponent("\(step)-\(side.workspaceName).png")
                XCTAssertTrue(frame.bitmap.writePNG(to: destination), "Could not write \(destination.path)")
            }
        }
        return frames.mapValues(\.digest)
    }
}
