@testable import DJRig
import XCTest

extension RigFeedTests {
    private var untitled: [String: Any] {
        ["title": NSNull(), "artist": NSNull()]
    }

    private func untitledDeck(_ generation: Int) -> [String: Any] {
        ["load_generation": generation].merging(untitled) { $1 }
    }

    func testStaleToReceivingCannotResurrectEjectedDeckAtSameGeneration() throws {
        var state = RigFeedState(phase: .open)
        try deliver(rigSource(1, at: 5000), to: &state)
        try deliver(rigDeck(2, at: 5010, with: ["load_generation": 3]), to: &state)
        let eject: [String: Any] = ["load_generation": 3, "state": "unloaded", "loaded": false]
        try deliver(rigDeck(3, at: 5020, with: eject), to: &state)
        try deliver(rigSource(4, at: 5030, state: "stale"), to: &state)
        try deliver(rigSource(5, at: 5100), to: &state)
        try deliver(rigDeck(6, at: 5110, elapsed: 42, with: untitledDeck(3)), to: &state)
        let readout = state.snapshot(at: 5110)
        XCTAssertNil(readout.decks[3]?.elapsed)
        XCTAssertNil(readout.decks[3]?.title)
        XCTAssertNil(readout.metadataGuidance(for: 3))
        try deliver(rigDeck(7, at: 5120, elapsed: 1, with: untitledDeck(4)), to: &state)
        XCTAssertEqual(state.snapshot(at: 5120).decks[3]?.elapsed, 1)
    }

    func testLoadedDeckWithoutTitleShowsFreshFieldsAndNeverRestoresOldTitle() throws {
        var state = RigFeedState(phase: .open)
        try deliver(rigSource(1, at: 5000), to: &state)
        try deliver(rigDeck(2, at: 5010, with: ["load_generation": 3]), to: &state)
        try deliver(rigSource(4, at: 5030, state: "stale"), to: &state)
        XCTAssertEqual(state.snapshot(at: 5030).decks[3]?.notice, "Deck telemetry stale")
        XCTAssertNil(state.snapshot(at: 5030).metadataGuidance(for: 3), "Stale decks get no metadata advice")

        // OSC is restored: a loaded deck reports fields but no title or artist.
        try deliver(rigSource(5, at: 5100), to: &state)
        XCTAssertNil(state.snapshot(at: 5100).decks[3]?.title)
        try deliver(rigDeck(6, at: 5110, elapsed: 42, with: untitledDeck(3)), to: &state)
        let restored = state.snapshot(at: 5110)
        XCTAssertEqual(restored.decks[3]?.elapsed, 42)
        XCTAssertEqual(restored.decks[3]?.playing, true)
        XCTAssertNil(restored.decks[3]?.title)
        XCTAssertNil(restored.decks[3]?.artist)
        XCTAssertEqual(restored.decks[3]?.notice, "Track metadata unavailable")
        XCTAssertTrue(restored.hasLiveDeckData)
        XCTAssertEqual(restored.deckReadings[3]?.hasLoadedTrack, true)
        let advice = try XCTUnwrap(restored.metadataGuidance(for: 3))
        XCTAssertTrue(advice.contains("Deck C"))
        XCTAssertTrue(advice.contains("no title or artist"))
        XCTAssertTrue(advice.contains("don't reload a playing deck"))
        XCTAssertNil(restored.metadataGuidance(for: 4))

        // Late metadata replaces the notice; losing it again does not bring the title back from memory.
        try deliver(rigDeck(7, at: 5120, elapsed: 43, with: ["load_generation": 3, "title": "Late"]), to: &state)
        XCTAssertEqual(state.snapshot(at: 5120).decks[3]?.title, "Late")
        XCTAssertNil(state.snapshot(at: 5120).metadataGuidance(for: 3))
        try deliver(rigDeck(8, at: 5130, elapsed: 44, with: untitledDeck(3)), to: &state)
        XCTAssertNil(state.snapshot(at: 5130).decks[3]?.title)
        XCTAssertNotNil(state.snapshot(at: 5130).metadataGuidance(for: 3))
    }

    func testEjectFenceStillHoldsWhileSourceKeepsReceiving() throws {
        var state = RigFeedState(phase: .open)
        try deliver(rigSource(1, at: 5000), to: &state)
        try deliver(rigDeck(2, at: 5010, with: ["load_generation": 3]), to: &state)
        let eject: [String: Any] = ["load_generation": 3, "state": "unloaded", "loaded": false]
        try deliver(rigDeck(3, at: 5020, with: eject), to: &state)
        try deliver(rigSource(4, at: 5030), to: &state)
        try deliver(rigDeck(5, at: 5040, with: untitledDeck(3)), to: &state)
        let readout = state.snapshot(at: 5040)
        XCTAssertNil(readout.decks[3]?.elapsed)
        XCTAssertNil(readout.metadataGuidance(for: 3))
    }

    func testOneDeckWithMetadataIsNamedAndNeverGetsAdvice() throws {
        var state = RigFeedState(phase: .open)
        try deliver(rigSource(1, at: 5000), to: &state)
        try deliver(rigDeck(2, at: 5010, with: ["title": "Fine"]), to: &state)
        try deliver(rigDeck(3, at: 5011, deck: 4, with: untitled), to: &state)
        let readout = state.snapshot(at: 5011)
        XCTAssertNil(readout.metadataGuidance(for: 3))
        let advice = try XCTUnwrap(readout.metadataGuidance(for: 4))
        XCTAssertTrue(advice.contains("Deck D"))
        XCTAssertTrue(advice.contains("Deck C has its title"))
        XCTAssertNil(readout.metadataGuidance(for: 1), "A deck without a reading has no advice")
    }

    func testPartialAndBlankMetadataAreReportedPrecisely() throws {
        var state = RigFeedState(phase: .open)
        try deliver(rigSource(1, at: 5000), to: &state)
        try deliver(rigDeck(2, at: 5010, with: ["title": "  ", "artist": "Only artist"]), to: &state)
        let artistOnly = state.snapshot(at: 5010)
        XCTAssertNil(artistOnly.decks[3]?.title)
        XCTAssertEqual(artistOnly.decks[3]?.notice, "Track title unavailable")
        XCTAssertEqual(artistOnly.decks[3]?.artist, "Only artist")
        XCTAssertTrue(try XCTUnwrap(artistOnly.metadataGuidance(for: 3)).contains("no title received"))

        try deliver(rigDeck(3, at: 5020, with: ["title": "Has title", "artist": NSNull()]), to: &state)
        let titleOnly = state.snapshot(at: 5020)
        XCTAssertNil(titleOnly.decks[3]?.notice)
        XCTAssertNil(titleOnly.metadataGuidance(for: 3))
    }

    func testMetadataAdviceExpiresWithTelemetryAndOnReplacement() throws {
        var state = RigFeedState(phase: .open)
        try deliver(rigSource(1, at: 5000), to: &state)
        try deliver(rigDeck(2, at: 5010, with: untitled), to: &state)
        XCTAssertNotNil(state.snapshot(at: 5010).metadataGuidance(for: 3))
        XCTAssertNil(state.snapshot(at: 6010).metadataGuidance(for: 3), "Expired telemetry makes no load claim")
        try deliver(rigDeck(3, at: 6020, with: ["load_generation": 2, "title": "Replacement"]), to: &state)
        XCTAssertEqual(state.snapshot(at: 6020).decks[3]?.title, "Replacement")
        XCTAssertNil(state.snapshot(at: 6020).metadataGuidance(for: 3))
    }
}
