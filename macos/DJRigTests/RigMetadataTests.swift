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
        XCTAssertEqual(readout.recoveryStatus(for: 1), "No deck frame received")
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
        XCTAssertTrue(missing.recoveryInstructions.contains("Wait for fresh deck data"))
        XCTAssertFalse(missing.recoveryInstructions.contains("Enable OSC"))
        XCTAssertTrue(missing.needsSenderRefresh)
        XCTAssertFalse(missing.playbackDetected)
        try deliver(rigDeck(7, at: 5060, deck: 4), to: &state)
        XCTAssertTrue(state.snapshot(at: 5060).playbackDetected)
        XCTAssertTrue(state.snapshot(at: 5060).recoveryInstructions.contains("Playback detected"))

        try deliver(rigSource(8, at: 5070, state: "stale"), to: &state)
        XCTAssertEqual(state.snapshot(at: 5070).recoveryStatus(for: 3), "Deck telemetry stale")
        try deliver(rigSource(9, at: 6100), to: &state)
        let refresh = track.merging(["load_generation": 5]) { $1 }
        try deliver(rigDeck(10, at: 6110, deck: 1, with: refresh), to: &state)
        let recovered = state.snapshot(at: 6110)
        XCTAssertEqual(recovered.recoveryStatus(for: 1), "La Noche 2 — Skrillex")
        XCTAssertFalse(recovered.needsTitleRecovery)
        XCTAssertTrue(recovered.recoveryInstructions.contains("Unverified: Deck B, Deck C, Deck D."))
        XCTAssertEqual(recovered.recoveryStatus(for: 3), "No live deck observation")
        XCTAssertEqual(state.snapshot(at: 7110).recoveryStatus(for: 1), "Deck telemetry stale")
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
        XCTAssertEqual(initial.recoveryStatus(for: 4), "Deck state unknown")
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

    @MainActor
    func testEachPausedDeckUsesOnlyProducerDisplayHistoryAndRecoversFromNewSnapshots() throws {
        for deck in 1 ... 4 {
            try exercisePausedDeckLoss(deck)
        }
    }

    @MainActor
    private func exercisePausedDeckLoss(_ deck: Int) throws {
        let title = "Paused \(deck)"
        let trackID = "track-\(deck)"
        let paused: [String: Any] = [
            "state": "paused", "playing": false, "title": title, "identity": "resolved", "track_id": trackID
        ]
        let missing: [String: Any] = [
            "loaded": NSNull(), "title": NSNull(), "artist": NSNull(), "identity": "missing"
        ]
        let unknown = missing.merging(["state": "unknown", "playing": false, "playing_source": "inferred"]) { $1 }
        let stale = staleDeck(title: title, trackID: trackID)
        let feed = FakeRigFeed()
        let session = RigSession(feed: feed)
        session.start()
        var state = RigFeedState(phase: .open)
        func sample(_ now: Double) -> RigReadout {
            feed.readout = state.snapshot(at: now)
            return session.sample(running: false, selection: RigSelection())
        }

        try deliver(rigSource(1, at: 5000), to: &state)
        try deliver(rigDeck(2, at: 5010, deck: deck, with: paused), to: &state)
        let initial = sample(5010)
        XCTAssertEqual(initial.resolvedLoad(for: deck)?.track, trackID)
        XCTAssertEqual(initial.deckReadings[deck]?.observedPlaying, false)
        XCTAssertNil(initial.lastKnownTitles[deck])

        let peer = deck % 4 + 1
        try deliver(rigDeck(3, at: 6010, deck: peer), to: &state)
        let idle = sample(6010)
        XCTAssertEqual(idle.health, "Live")
        XCTAssertNil(idle.lastKnownTitles[deck], "Local expiry alone cannot supply a historical title")
        XCTAssertEqual(idle.deckReadings[peer]?.observedPlaying, true)

        try deliver(rigDeck(4, at: 6011, deck: deck, elapsed: 2.918, with: unknown), to: &state)
        let resumedWithoutLoad = sample(6011)
        XCTAssertEqual(resumedWithoutLoad.decks[deck]?.notice, "Deck state unknown")
        XCTAssertNil(resumedWithoutLoad.lastKnownTitles[deck])
        XCTAssertNil(resumedWithoutLoad.resolvedLoad(for: deck))
        XCTAssertNil(resumedWithoutLoad.deckReadings[deck]?.transportPlaying)

        try deliver(rigDeck(5, at: 7011, deck: deck, with: stale), to: &state)
        let expiredAgain = sample(7011)
        assertStalePausedDeck(expiredAgain, deck: deck, title: title)
        XCTAssertNil(expiredAgain.stoppedStartupEvidence)

        try deliver(rigSource(6, at: 7020, state: "stale"), to: &state)
        assertStalePausedDeck(sample(7020), deck: deck, title: title)
        try deliver(rigDeck(7, at: 7030, deck: deck, with: stale), to: &state)
        assertStalePausedDeck(sample(7030), deck: deck, title: title)

        session.stop()
        session.start()
        try exerciseColdPausedDeck(deck, title: title, trackID: trackID, session: session, feed: feed)
    }

    private func assertStalePausedDeck(_ readout: RigReadout, deck: Int, title: String) {
        XCTAssertEqual(readout.lastKnownTitles, [deck: title])
        XCTAssertEqual(readout.decks[deck]?.notice, "Deck telemetry stale")
        XCTAssertNil(readout.decks[deck]?.title)
        XCTAssertNil(readout.decks[deck]?.elapsed)
        XCTAssertNil(readout.resolvedLoad(for: deck))
        XCTAssertNil(readout.deckReadings[deck]?.transportPlaying)
    }

    @MainActor
    private func exerciseColdPausedDeck(
        _ deck: Int, title: String, trackID: String, session: RigSession, feed: FakeRigFeed
    ) throws {
        // Relaunch starts a fresh reducer and socket, not a replay of the old load.
        var state = RigFeedState(phase: .open, requestedAt: 7100)
        func sample(_ now: Double) -> RigReadout {
            feed.readout = state.snapshot(at: now)
            return session.sample(running: false, selection: RigSelection())
        }
        try deliver(rigSource(1, at: 7110, state: "stale", session: otherRigSession), to: &state)
        let coldStale = staleDeck(title: title, trackID: trackID).merging(["session_id": otherRigSession]) { $1 }
        try deliver(rigDeck(2, at: 7110, deck: deck, with: coldStale), to: &state)
        assertStalePausedDeck(sample(7110), deck: deck, title: title)

        try deliver(rigSource(3, at: 7140, session: otherRigSession), to: &state)

        // Fresh sender metadata re-establishes identity; motion-driven transport remains inferred.
        let replacement: [String: Any] = [
            "session_id": otherRigSession, "state": "paused", "playing": false, "playing_source": "inferred",
            "title": title, "identity": "resolved", "track_id": trackID
        ]
        try deliver(rigDeck(4, at: 7150, deck: deck, with: replacement), to: &state)
        let loaded = sample(7150)
        XCTAssertEqual(loaded.decks[deck]?.title, title)
        XCTAssertNil(loaded.lastKnownTitles[deck])
        XCTAssertEqual(loaded.resolvedLoad(for: deck)?.session, otherRigSession)
        XCTAssertEqual(loaded.resolvedLoad(for: deck)?.track, trackID)

        let playing = replacement.merging(["state": "playing", "playing": true]) { $1 }
        try deliver(rigDeck(5, at: 7200, deck: deck, with: playing), to: &state)
        let inferredPlay = sample(7200)
        XCTAssertEqual(inferredPlay.deckReadings[deck]?.transportPlaying, true)
        XCTAssertNil(inferredPlay.deckReadings[deck]?.observedPlaying)
        try deliver(rigDeck(6, at: 7250, deck: deck, with: replacement), to: &state)
        let inferredPause = sample(7250)
        XCTAssertEqual(inferredPause.deckReadings[deck]?.transportPlaying, false)
        XCTAssertNil(inferredPause.deckReadings[deck]?.observedPlaying)
        XCTAssertEqual(inferredPause.decks[deck]?.playbackInferred, true)
        let observedPause = replacement.merging(["playing_source": "observed"]) { $1 }
        try deliver(rigDeck(7, at: 7300, deck: deck, with: observedPause), to: &state)
        XCTAssertEqual(sample(7300).deckReadings[deck]?.observedPlaying, false)
    }

    func testLastKnownTitleClearsOnEjectOrNewLoad() throws {
        let stale = staleDeck(title: "Previous Title", trackID: "last-id")
        let unknown: [String: Any] = ["state": "unknown", "loaded": NSNull(), "title": NSNull()]
        for change in [
            unknown.merging(["load_generation": 2]) { $1 },
            ["state": "unloaded", "loaded": false]
        ] {
            var state = RigFeedState(phase: .open)
            try deliver(rigSource(1, at: 5000), to: &state)
            try deliver(rigDeck(2, at: 6010, with: stale), to: &state)
            XCTAssertEqual(state.snapshot(at: 6010).lastKnownTitles[3], "Previous Title")
            try deliver(rigDeck(3, at: 6020, with: change), to: &state)
            XCTAssertNil(state.snapshot(at: 6020).lastKnownTitles[3])
            try deliver(rigDeck(4, at: 6030, with: stale), to: &state)
            XCTAssertNil(state.snapshot(at: 6030).lastKnownTitles[3], "Old generation cannot restore its title")
        }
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
