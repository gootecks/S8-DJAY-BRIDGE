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
        XCTAssertTrue(restored.recoveryInstructions.contains("Playback detected"))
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

    func testRecoveryReportsTitlesOnlyForFreshDecksAndWarnsAboutHiddenPlayback() throws {
        var state = RigFeedState(phase: .open)
        try deliver(rigSource(1, at: 5000), to: &state)
        try deliver(rigDeck(2, at: 5010, with: ["title": "Fine"]), to: &state)
        try deliver(rigDeck(3, at: 5011, deck: 4, with: untitled), to: &state)
        let readout = state.snapshot(at: 5011)
        XCTAssertNil(readout.metadataGuidance(for: 3))
        let advice = try XCTUnwrap(readout.metadataGuidance(for: 4))
        XCTAssertTrue(advice.contains("Deck D"))
        XCTAssertEqual(readout.recoveryStatus(for: 3), "Fine — Artist")
        XCTAssertEqual(readout.recoveryStatus(for: 4), "Waiting for title")
        XCTAssertEqual(readout.recoveryStatus(for: 1), "Waiting for deck data")
        XCTAssertTrue(readout.needsTitleRecovery)
        XCTAssertNil(readout.metadataGuidance(for: 1), "A deck without a reading has no advice")
    }

    func testSameTrackReloadWaitsForFreshMetadataOnItsOwnDeck() throws {
        var state = RigFeedState(phase: .open)
        let track: [String: Any] = [
            "title": "La Noche 2", "artist": "Skrillex", "duration": 144.56694,
            "load_generation": 3, "playing": false, "state": "paused"
        ]
        try deliver(rigSource(1, at: 5000), to: &state)
        try deliver(rigDeck(2, at: 5010, deck: 1, with: track), to: &state)
        try deliver(rigDeck(3, at: 5020, deck: 3, with: track), to: &state)
        let eject: [String: Any] = ["load_generation": 3, "state": "unloaded", "loaded": false]
        try deliver(rigDeck(4, at: 5030, deck: 1, with: eject), to: &state)
        XCTAssertEqual(state.snapshot(at: 5030).recoveryStatus(for: 1), "No track loaded")

        let reload = track.merging(untitledDeck(4)) { $1 }
        try deliver(rigDeck(5, at: 5040, deck: 1, with: reload), to: &state)
        try deliver(rigDeck(6, at: 5050, deck: 1, with: track), to: &state)
        let missing = state.snapshot(at: 5050)
        XCTAssertTrue(missing.needsTitleRecovery)
        XCTAssertNil(missing.decks[1]?.title)
        XCTAssertNil(missing.decks[1]?.artist)
        XCTAssertEqual(missing.recoveryStatus(for: 1), "Waiting for title")
        XCTAssertEqual(missing.recoveryStatus(for: 3), "La Noche 2 — Skrillex")
        XCTAssertTrue(missing.recoveryInstructions.contains("Enable OSC"))
        XCTAssertTrue(missing.needsSenderRefresh)
        XCTAssertFalse(missing.playbackDetected)
        try deliver(rigDeck(7, at: 5060, deck: 4), to: &state)
        XCTAssertTrue(state.snapshot(at: 5060).playbackDetected)
        XCTAssertTrue(state.snapshot(at: 5060).recoveryInstructions.contains("Playback detected"))

        try deliver(rigSource(8, at: 5070, state: "stale"), to: &state)
        XCTAssertEqual(state.snapshot(at: 5070).recoveryStatus(for: 3), "Waiting for deck data")
        try deliver(rigSource(9, at: 6100), to: &state)
        let refresh = track.merging(["load_generation": 5]) { $1 }
        try deliver(rigDeck(10, at: 6110, deck: 1, with: refresh), to: &state)
        let recovered = state.snapshot(at: 6110)
        XCTAssertEqual(recovered.recoveryStatus(for: 1), "La Noche 2 — Skrillex")
        XCTAssertFalse(recovered.needsTitleRecovery)
        XCTAssertFalse(recovered.recoveryInstructions.contains("Enable OSC"))
        XCTAssertEqual(recovered.recoveryStatus(for: 3), "Waiting for deck data")
        XCTAssertEqual(state.snapshot(at: 7110).recoveryStatus(for: 1), "Waiting for deck data")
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

    private func coldDecks() throws -> RigFeedState {
        var state = RigFeedState(phase: .open)
        try deliver(rigSource(1, at: 5000), to: &state)
        for deck in 1 ... 4 {
            try deliver(coldDeck(UInt64(deck + 1), at: 5010, deck: deck), to: &state)
        }
        return state
    }

    private func coldDeck(
        _ sequence: UInt64, at time: Double, deck: Int, with overrides: [String: Any] = [:]
    ) -> [String: Any] {
        let parked: [String: Any] = [
            "state": "unknown", "loaded": NSNull(), "playing": false, "playing_source": "inferred"
        ]
        return rigDeck(sequence, at: time, deck: deck, with: parked.merging(untitled) { $1 }.merging(overrides) { $1 })
    }

    func testColdPausedObservationsCanQualifyWithoutClaimingLoadedTracks() throws {
        var state = try coldDecks()
        let initial = state.snapshot(at: 5010)
        XCTAssertNotNil(initial.stoppedStartupEvidence)
        XCTAssertTrue(initial.needsSenderRefresh)
        XCTAssertFalse(initial.hasLiveDeckData)
        XCTAssertEqual(initial.recoveryStatus(for: 4), "Waiting for deck data")
        XCTAssertNil(initial.deckReadings[4]?.observedPlaying)

        var recovery = RigTitleRecovery()
        recovery.begin(at: 5)
        XCTAssertNil(recovery.observe(initial.stoppedStartupEvidence, at: 5.01))
        XCTAssertNil(recovery.observe(state.snapshot(at: 5510).stoppedStartupEvidence, at: 5.51))
        XCTAssertNil(state.snapshot(at: 6010).stoppedStartupEvidence, "Replayed paused samples aren't new evidence")
        for deck in 1 ... 4 {
            try deliver(coldDeck(UInt64(deck + 5), at: 6011, deck: deck), to: &state)
        }
        let resumed = try XCTUnwrap(state.snapshot(at: 6011).stoppedStartupEvidence)
        XCTAssertEqual(recovery.observe(resumed, at: 6.011), resumed)
        XCTAssertTrue(recovery.continueAttempt(at: 6.512))
        XCTAssertFalse(recovery.continueAttempt(at: 7.513), "A blocked main actor cannot keep stale permission")
        XCTAssertNil(recovery.observe(resumed, at: 7.513), "Never restart the sender again this session")
    }

    func testUnknownOrMovingHiddenDeckPreventsAutomaticRefresh() throws {
        var state = try coldDecks()
        try deliver(coldDeck(6, at: 5020, deck: 4, with: ["time": NSNull()]), to: &state)
        XCTAssertNil(state.snapshot(at: 5020).stoppedStartupEvidence)
        try deliver(coldDeck(7, at: 5030, deck: 4, with: ["playing": NSNull()]), to: &state)
        XCTAssertNil(state.snapshot(at: 5030).stoppedStartupEvidence)
        try deliver(coldDeck(8, at: 5040, deck: 4, with: ["playing": true]), to: &state)
        XCTAssertNil(state.snapshot(at: 5040).stoppedStartupEvidence)
        XCTAssertTrue(state.snapshot(at: 5040).playbackDetected)
        try deliver(rigSource(9, at: 5050, state: "stale"), to: &state)
        XCTAssertNil(state.snapshot(at: 5050).stoppedStartupEvidence)
    }

    func testStartupStabilityIsResetByPositionChangeRevocationAndLongPollGap() throws {
        var state = try coldDecks()
        let initial = try XCTUnwrap(state.snapshot(at: 5010).stoppedStartupEvidence)
        try deliver(coldDeck(6, at: 5100, deck: 4, with: ["time": 8]), to: &state)
        let moved = try XCTUnwrap(state.snapshot(at: 5100).stoppedStartupEvidence)

        var recovery = RigTitleRecovery()
        recovery.begin(at: 0)
        XCTAssertNil(recovery.observe(initial, at: 0))
        XCTAssertNil(recovery.observe(initial, at: 0.5))
        XCTAssertNil(recovery.observe(moved, at: 1))
        XCTAssertNil(recovery.observe(moved, at: 1.5))
        XCTAssertNil(recovery.observe(nil, at: 1.75))
        XCTAssertNil(recovery.observe(moved, at: 2))
        XCTAssertNil(recovery.observe(moved, at: 3))
        XCTAssertNil(recovery.observe(moved, at: 29))
        XCTAssertNil(recovery.observe(moved, at: 29.5))
        XCTAssertNil(recovery.observe(moved, at: 30))
    }

    func testOwnedExitOpensOneFreshWindowAfterStartupButNotDuringPlayback() throws {
        let initial = try XCTUnwrap(coldDecks().snapshot(at: 5010).stoppedStartupEvidence)
        let fresh = RigTitleRecovery.Evidence(session: "replacement", decks: initial.decks)
        var recovery = RigTitleRecovery()
        recovery.begin(at: 0)

        XCTAssertNil(recovery.observe(initial, at: 45))
        XCTAssertTrue(recovery.receiverExited(1, at: 46, inhibit: false))
        XCTAssertNil(recovery.observe(fresh, at: 46))
        XCTAssertNil(recovery.observe(fresh, at: 46.5))
        XCTAssertEqual(recovery.observe(fresh, at: 47), fresh)
        XCTAssertFalse(recovery.receiverExited(1, at: 48, inhibit: false))
        XCTAssertNil(recovery.observe(fresh, at: 48))

        XCTAssertTrue(recovery.receiverExited(2, at: 49, inhibit: true))
        XCTAssertNil(recovery.observe(fresh, at: 49))
        XCTAssertNil(recovery.observe(fresh, at: 49.5))
        XCTAssertNil(recovery.observe(fresh, at: 50))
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
