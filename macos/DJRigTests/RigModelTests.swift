@testable import DJRig
import S8Views
import XCTest

@MainActor
final class RigModelWorkspaceTests: XCTestCase {
    private func defaults() throws -> UserDefaults {
        let name = "RigModelWorkspaceTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    func testPhysicalSelectionMirrorsWithoutPinning() throws {
        let model = try RigModel(defaults: defaults())
        model.hardware.onControl?("S8_RIG deck left 3")
        model.poll()
        XCTAssertEqual(model.workspace.deck(.left), 3)
        XCTAssertNil(model.workspace.pinnedDeck(.left))
        XCTAssertEqual(model.panels.selection.left, 3)
        XCTAssertEqual(model.panels.selection.right, 2)
        XCTAssertNil(model.workspace.pinnedDeck(.right))
    }

    func testSelectPinsThroughWorkspaceAndSurvivesPhysicalChange() throws {
        let store = try defaults()
        let model = RigModel(defaults: store)
        model.select(4, on: .right)
        XCTAssertEqual(model.workspace.pinnedDeck(.right), 4)
        XCTAssertNil(model.workspace.pinnedDeck(.left))
        model.hardware.onControl?("S8_RIG deck right 2")
        model.poll()
        XCTAssertEqual(model.panels.selection.right, 4)
        XCTAssertEqual(store.integer(forKey: RigWorkspace.pinKeys[.right] ?? ""), 4)
    }

    func testLegacyChoiceMigratesOnceAndUnpinSticks() throws {
        let fresh = try RigModel(defaults: defaults())
        XCTAssertNil(fresh.workspace.pinnedDeck(.left))
        XCTAssertNil(fresh.workspace.pinnedDeck(.right))

        let store = try defaults()
        store.set(3, forKey: RigSelection.Side.left.key)
        store.set(2, forKey: RigSelection.Side.right.key)
        let migrated = RigModel(defaults: store)
        XCTAssertEqual(migrated.workspace.pinnedDeck(.left), 3)
        XCTAssertNil(migrated.workspace.pinnedDeck(.right))

        migrated.workspace.unpinDeck(on: .left)
        let relaunched = RigModel(defaults: store)
        XCTAssertNil(relaunched.workspace.pinnedDeck(.left))
    }

    func testMissingAndMalformedControlsChangeNothing() throws {
        let model = try RigModel(defaults: defaults())
        let before = model.workspace.surfaces
        let lines = [
            "", "S8_RIG", "S8_RIG deck left 2", "S8_RIG deck left x",
            "S8_RIG browse middle 1", "S8_RIG press left sideways"
        ]
        for line in lines {
            model.hardware.onControl?(line)
        }
        XCTAssertEqual(model.workspace.surfaces, before)
    }

    func testDefaultRoutesBrowseToDjayButKeepsSelectorAndDisplayControls() throws {
        let model = try RigModel(defaults: defaults())
        let original = model.workspace.page(.left)
        model.hardware.onControl?("S8_RIG browse left 1")
        model.hardware.onControl?("S8_RIG press right down")
        XCTAssertEqual(model.workspace.page(.left), original)
        XCTAssertFalse(model.workspace.isPressed(.right))
        model.hardware.onControl?("S8_RIG deck right 4")
        model.hardware.onControl?("S8_CONTROL display_button left 6 down")
        XCTAssertEqual(model.workspace.deck(.right), 4)
        XCTAssertEqual(model.workspace.page(.left), .browser)
    }

    func testPageOutputResendsChangedSnapshotsAndSkipsIdenticalFrames() {
        var output = RigPageOutput()
        let first = RigPageInput(page: .deck, deck: DeckSnapshot(deck: 1, title: "One"))
        let second = RigPageInput(page: .deck, deck: DeckSnapshot(deck: 2, title: "Two"))
        XCTAssertNotNil(output.next(left: first, right: second))
        XCTAssertNil(output.next(left: first, right: second))

        let changed = RigPageInput(page: .deck, deck: DeckSnapshot(deck: 1, title: "One", playing: true))
        XCTAssertEqual(output.next(left: changed, right: second)?.left, changed)
        output.reset()
        XCTAssertNotNil(output.next(left: changed, right: second))
    }

    func testPollDoesNotDriveHardwareWhileNotRunning() throws {
        let model = try RigModel(defaults: defaults())
        model.poll()
        XCTAssertFalse(model.hardware.isRunning)
        XCTAssertEqual(model.workspace.input(.left, decks: [:]).deck.deck, 1)
    }

    func testBackToLiveExitsAnExampleWithoutUnlocking() throws {
        let rig = try OperatorRig()
        defer { rig.teardown() }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let example = DeckSnapshot(deck: 1, title: "Recorded example")
        try example.encoded().write(to: url)

        rig.model.showExample(from: url)
        XCTAssertEqual(rig.model.panels.laptopDeck(on: .left), example)
        rig.model.preflight.lock()
        rig.model.showLive()

        XCTAssertTrue(rig.model.isLocked)
        XCTAssertFalse(rig.model.showingExample)
        XCTAssertNil(rig.model.panels.laptopDeck(on: .left)?.title)
        rig.model.showExample(from: url)
        XCTAssertFalse(rig.model.showingExample, "entering the example is still blocked while locked")
    }
}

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
