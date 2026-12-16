@testable import DJRig
import Foundation
@testable import S8Views
import XCTest

@MainActor
final class RigRoutedPanelTests: XCTestCase {
    func testRightPressRefusesOnOrdinaryBrowseAndDeckButtonCancels() async throws {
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
        XCTAssertEqual(workspace.page(.right), .browser)
        let refused = try records(workspace, named: "right-base-refused")
        XCTAssertNotEqual(refused[.right], browse[.right])
        XCTAssertEqual(refused[.left], browse[.left])

        controls.handle("S8_CONTROL display_button right 3 down")
        controls.handle("S8_CONTROL display_button right 3 up")
        let returned = try records(workspace, named: "right-base-returned")
        XCTAssertEqual(returned, deck)
    }

    func testLeftTurnOpensAnOverlayAndLeftPressRefusesWithoutClosingIt() async throws {
        let (controls, workspace) = try await makeControls(.left)
        let deck = try records(workspace, named: "left-overlay-deck")
        controls.handle("S8_RIG browse left 1")
        XCTAssertEqual(workspace.basePage(.left), .deck)
        XCTAssertEqual(workspace.overlayPage(.left), .browser)
        let browse = try records(workspace, named: "left-overlay-browse")
        XCTAssertNotEqual(browse[.left], deck[.left])
        XCTAssertEqual(browse[.right], deck[.right])

        pressBrowse(.left, through: controls)
        XCTAssertEqual(workspace.overlayPage(.left), .browser)
        let refused = try records(workspace, named: "left-overlay-refused")
        XCTAssertNotEqual(refused[.left], browse[.left])
        XCTAssertEqual(refused[.right], browse[.right])

        workspace.close(.left)
        XCTAssertNil(workspace.overlayPage(.left))
        let returned = try records(workspace, named: "left-overlay-closed")
        XCTAssertEqual(returned, deck)
    }

    func testOnlyOwnedPressRestoresLinkedExpansionAndPreservesPins() async throws {
        let (controls, workspace) = try await makeControls(.right)
        controls.handle("S8_CONTROL display_button right 6 down")
        controls.handle("S8_CONTROL display_button right 6 up")
        workspace.setPagePinned(true, on: .left)
        workspace.setPagePinned(true, on: .right)
        workspace.select(2, on: .right)
        controls.handle("S8_RIG deck right 4")
        workspace.setLinked(true)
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
}

extension RigRoutedPanelTests {
    func testCoachMixReferenceDoesNotFollowPhysicalLayerOrAnnouncement() async throws {
        let (controls, workspace) = try await makeControls(.right)
        workspace.show(.coach, on: .left)
        workspace.setPagePinned(true, on: .left)
        let decks = try snapshots([
            rigSource(1, at: 5000),
            rigDeck(2, at: 5001, deck: 1, with: ["title": "Main"]),
            rigDeck(3, at: 5002, deck: 2, with: ["title": "Incoming"]),
            rigDeck(4, at: 5003, deck: 3, elapsed: 290, with: [
                "title": "Announcement", "loop_active": true, "loop_in": 285, "loop_out": 295
            ])
        ])
        let before = workspace.input(.left, decks: decks)
        XCTAssertEqual(before.partner?.deck, 2)
        let announcement = try XCTUnwrap(before.physicalPartner)
        XCTAssertEqual(announcement.deck, 3)
        XCTAssertEqual(announcement.loopActive, true)
        XCTAssertTrue(RigPageContent.timing(announcement).text.hasPrefix("LOOP ACTIVE"))
        XCTAssertFalse(RigPageContent.timing(announcement).ending)

        controls.handle("S8_RIG deck left 3")
        let switched = workspace.input(.left, decks: decks)
        XCTAssertEqual(switched.deck.deck, 1, "Layer changes must not silently choose a new mix")
        XCTAssertEqual(switched.partner?.deck, 2)
        XCTAssertEqual(switched.physicalPartner?.deck, 1)
        let oldFrame = RigPageRenderer.render(before)
        let layerFrame = RigPageRenderer.render(switched)
        let footer = Int(switched.layout.footer.minY) * layerFrame.width * 4
        XCTAssertEqual(oldFrame.rgba[..<footer], layerFrame.rgba[..<footer])
        XCTAssertNotEqual(oldFrame.rgba[footer...], layerFrame.rgba[footer...])

        workspace.setCoachPair(left: 3, right: 2)
        let chosen = workspace.input(.left, decks: decks)
        XCTAssertEqual(chosen.deck.deck, 3)
        XCTAssertEqual(chosen.partner?.deck, 2)
        let mixFrame = RigPageRenderer.render(chosen)
        XCTAssertNotEqual(layerFrame.rgba[..<footer], mixFrame.rgba[..<footer])
        XCTAssertEqual(layerFrame.rgba[footer...], mixFrame.rgba[footer...])
    }

    func testCoachPairStaysFixedWhilePartnerFollowsBothPinnedSurfaces() throws {
        let workspace = RigWorkspace(defaults: makeWorkspaceDefaults(for: self))
        workspace.setCoachPair(left: 3, right: 4)
        workspace.physical(3, on: .left)
        workspace.physical(4, on: .right)
        let deckA = DeckSnapshot(deck: 1, title: "A track")
        let deckB = DeckSnapshot(deck: 2, title: "B track", elapsed: 15, duration: 120)
        let deckC = DeckSnapshot(deck: 3, title: "C track")
        let deckD = DeckSnapshot(deck: 4, title: "D track")
        var decks = [1: deckA, 2: deckB, 3: deckC, 4: deckD]

        workspace.select(1, on: .left)
        workspace.select(2, on: .right)
        XCTAssertEqual(workspace.input(.left, decks: decks, page: .coach).physicalPartner, deckC)
        XCTAssertEqual(workspace.input(.right, decks: decks, page: .coach).physicalPartner, deckD)
        // Hold the new C/D pins while the selectors return to A/B.
        workspace.select(3, on: .left)
        workspace.select(4, on: .right)
        workspace.physical(1, on: .left)
        workspace.physical(2, on: .right)
        let left = workspace.input(.left, decks: decks, page: .coach)
        let right = workspace.input(.right, decks: decks, page: .coach)
        XCTAssertEqual(left.deck, deckC)
        XCTAssertEqual(left.partner, deckD)
        XCTAssertEqual(left.physicalPartner, deckA)
        XCTAssertEqual(right.deck, deckD)
        XCTAssertEqual(right.partner, deckC)
        XCTAssertEqual(right.physicalPartner, deckB)

        // B starts playing outside the C/D mix pair: only the right physical footer sees it.
        let paused = try capture((left, right))
        decks[2] = DeckSnapshot(deck: 2, title: "B track", elapsed: 15, duration: 120, playing: true)
        let playing = try capture((
            workspace.input(.left, decks: decks, page: .coach),
            workspace.input(.right, decks: decks, page: .coach)
        ))
        XCTAssertEqual(paused[.left]?.bytes, playing[.left]?.bytes)
        XCTAssertNotEqual(paused[.right]?.bytes, playing[.right]?.bytes)

        decks.removeValue(forKey: 2)
        XCTAssertEqual(
            workspace.input(.right, decks: decks, page: .coach).physicalPartner,
            DeckSnapshot(deck: 2, notice: "No live deck data")
        )
    }

    func testCoachReplayShowsLivePairInBothFocusDirections() async throws {
        let (_, workspace) = try await makeControls(.right)
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../docs/s8/rig-replay-coach.json")
        let data = try Data(contentsOf: fixture)
        let frames = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        var input = [rigSource(1, at: 5000)]
        for frame in frames {
            let deck = try XCTUnwrap(frame["deck"] as? Int)
            XCTAssertEqual(frame["playing"] as? Bool, true)
            input.append(rigDeck(UInt64(deck + 1), at: 5000 + Double(deck), deck: deck, with: frame))
        }
        let decks = try snapshots(input)
        workspace.show(.coach, on: .left)
        workspace.show(.coach, on: .right)
        let left = workspace.input(.left, decks: decks)
        let right = workspace.input(.right, decks: decks)
        XCTAssertEqual(RigPageContent.pairLines(left.deck, left.partner), [
            "Live tempo: B -0.0 BPM vs A", "Live key 8A → 9A: +1"
        ])
        XCTAssertEqual(RigPageContent.pairLines(right.deck, right.partner), [
            "Live tempo: A +0.0 BPM vs B", "Live key 9A → 8A: −1"
        ])
        XCTAssertNotEqual(RigPageRenderer.render(left), RigPageRenderer.render(right))
    }

    func testCoachUsesOnlySupportedMusicalEvidenceAndDropsUnprovenClaims() async throws {
        let (_, workspace) = try await makeControls(.right)
        workspace.show(.coach, on: .left)
        let first: [String: Any] = [
            "schema": "coach/1", "bpm": 124.0, "key": "8A", "bar": 42, "beat": 1, "section": "Verse",
            "next": "Chorus", "line_fader": 0.9, "bass": 1.25, "drums": 0.0, "audible": true
        ]
        var second = first
        second["bpm"] = 126.0
        second["key"] = "9A"
        let base = [rigSource(1, at: 5000), rigDeck(2, at: 5001, deck: 1, with: ["coach": first])]
        let active = try workspace.input(.left, decks: snapshots(
            base + [rigDeck(3, at: 5002, deck: 2, with: ["coach": second])]
        ))
        XCTAssertEqual(RigPageContent.pairLines(active.deck, active.partner), [
            "Live tempo: B +2.0 BPM vs A", "Live key 8A → 9A: +1"
        ])
        XCTAssertEqual(RigPageContent.phraseLines(active.deck.coach), ["Verse · Deck bar 42", "Next: Chorus"])
        XCTAssertFalse(RigPageContent.sustainedBassOverlap(active.deck, active.partner), "One sample is not two beats")

        second.removeValue(forKey: "audible")
        let uncertain = try workspace.input(.left, decks: snapshots(
            base + [rigDeck(3, at: 5002, deck: 2, with: ["coach": second])]
        ))
        XCTAssertEqual(
            RigPageContent.pairLines(uncertain.deck, uncertain.partner),
            ["Live BPM/key need audible playback on both decks"]
        )
        XCTAssertNotEqual(RigPageRenderer.render(active), RigPageRenderer.render(uncertain))

        let empty = workspace.input(.left, decks: [:])
        XCTAssertEqual(
            RigPageContent.pairLines(empty.deck, empty.partner),
            ["Pair evidence needs track data on both decks"]
        )
        let emptyFrame = RigPageRenderer.render(empty)
        XCTAssertNotEqual(RigPageRenderer.render(active), emptyFrame)
        let legacy = try [0.25, 0.75].map { phase in
            let decks = try snapshots([
                rigSource(1, at: 5000), rigDeck(2, at: 5001, deck: 1, with: ["phase": phase]),
                rigDeck(3, at: 5002, deck: 2, with: ["phase": phase])
            ])
            return workspace.input(.left, decks: decks)
        }
        XCTAssertEqual(RigPageContent.pairLines(legacy[0].deck, legacy[0].partner), [
            "Pair evidence needs BPM or Camelot keys on both decks"
        ])
        XCTAssertEqual(
            RigPageRenderer.render(legacy[0]),
            RigPageRenderer.render(legacy[1]),
            "Equal phase is not phrase lock"
        )
    }

    private func snapshots(_ frames: [[String: Any]]) throws -> [Int: DeckSnapshot] {
        var feed = RigFeedState(phase: .open)
        var now = 0.0
        for frame in frames {
            let data = try JSONSerialization.data(withJSONObject: frame)
            now = try XCTUnwrap(frame["published_monotonic_ms"] as? Double)
            try feed.receive(HubFrame.makeDecoder().decode(HubFrame.self, from: data), at: now)
        }
        return feed.snapshot(at: now).decks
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
        let inputs = (left: workspace.input(.left, decks: decks), right: workspace.input(.right, decks: decks))
        let frames = try capture(inputs)
        workspace.submitLoadContext(inputs.left, on: .left)
        workspace.submitLoadContext(inputs.right, on: .right)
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
