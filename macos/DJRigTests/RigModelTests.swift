@testable import DJRig
import S8Views
import XCTest

final class RigModelTests: XCTestCase {
    func testOfflineExampleIsOptInAndNeverSentToPanels() {
        var panels = RigPanels()
        var output = RigPanelOutput()
        let example = DeckSnapshot(deck: 1, title: "Bundled track", playing: true)

        XCTAssertFalse(panels.livePair.left.hasTrack)
        XCTAssertFalse(panels.livePair.right.hasTrack)
        XCTAssertNil(output.next(for: panels, running: false))

        panels.example = example
        XCTAssertEqual(panels.laptopDeck(on: .left), example)
        XCTAssertNil(panels.laptopDeck(on: .right))
        let presented = output.next(for: panels, running: true)
        XCTAssertEqual(presented?.left.deck, 1)
        XCTAssertEqual(presented?.left.hasTrack, false)
        XCTAssertEqual(presented?.right.hasTrack, false)

        panels.example = nil
        XCTAssertEqual(panels.laptopDeck(on: .left)?.hasTrack, false)
        XCTAssertNil(output.next(for: panels, running: true))
    }

    func testLiveFeedChangesReachHardwareWhileExampleStaysOnLaptop() {
        let left = DeckSnapshot(deck: 3, title: "Live C")
        let right = DeckSnapshot(deck: 4, title: "Live D")
        let example = DeckSnapshot(deck: 1, title: "Bundled track")
        var panels = RigPanels(selection: RigSelection(left: 3, right: 4))
        var output = RigPanelOutput()
        _ = output.next(for: panels, running: true)

        panels.example = example
        panels.readout = RigReadout(health: "Live", decks: [3: left, 4: right])
        XCTAssertEqual(output.next(for: panels, running: true), RigDeckPair(left: left, right: right))
        XCTAssertEqual(panels.laptopDeck(on: .left), example)

        panels.example = nil
        XCTAssertEqual(panels.laptopDeck(on: .left), left)
        XCTAssertEqual(panels.laptopDeck(on: .right), right)
    }

    func testSelectionRejectsCrossSideAndOutOfRangeValues() {
        var panels = RigPanels(selection: RigSelection(left: 4, right: -1))
        XCTAssertEqual(panels.livePair.left.deck, 1)
        XCTAssertEqual(panels.livePair.right.deck, 2)

        XCTAssertTrue(panels.selection.select(3, on: .left))
        XCTAssertTrue(panels.selection.select(4, on: .right))
        XCTAssertFalse(panels.selection.select(2, on: .left))
        XCTAssertFalse(panels.selection.select(1, on: .right))
        XCTAssertEqual(panels.livePair.left.deck, 3)
        XCTAssertEqual(panels.livePair.right.deck, 4)
    }

    func testOutputClearsLostDeckAndResendsAfterRestart() {
        var panels = RigPanels()
        var output = RigPanelOutput()
        panels.readout = RigReadout(health: "Live", decks: [1: DeckSnapshot(deck: 1, title: "Live track")])
        XCTAssertEqual(output.next(for: panels, running: true)?.left.title, "Live track")
        XCTAssertNil(output.next(for: panels, running: true))

        panels.readout = RigReadout(health: "Offline", decks: [:])
        let offline = output.next(for: panels, running: true)
        XCTAssertEqual(offline?.left.hasTrack, false)
        XCTAssertNil(output.next(for: panels, running: true))
        XCTAssertNil(output.next(for: panels, running: false))
        XCTAssertEqual(output.next(for: panels, running: true), offline)
    }
}
