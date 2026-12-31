@testable import DJRig
import Foundation
import XCTest

final class RigFeedTests: XCTestCase {
    func testDeckSnapshotsProjectCrossfaderAndRevokeItOnSourceLoss() throws {
        var state = RigFeedState(phase: .open)
        try deliver(rigSource(1, at: 1000), to: &state)
        let coach: [String: Any] = [
            "schema": "coach/1", "line_fader": 0.8, "crossfader": 0.25, "stem_routing_blocked": true
        ]
        for deck in 1 ... 4 {
            try deliver(rigDeck(UInt64(deck + 1), at: 1010, deck: deck, with: ["coach": coach]), to: &state)
            let snapshot = state.snapshot(at: 1010).decks[deck]?.coach
            XCTAssertEqual(snapshot?.crossfader, 0.25)
            XCTAssertEqual(snapshot?.stemRoutingBlocked, true)
            XCTAssertNil(snapshot?.audible)
        }
        var malformed = coach
        malformed["crossfader"] = 1.1
        try deliver(rigDeck(6, at: 1020, with: ["coach": malformed]), to: &state)
        XCTAssertNil(state.snapshot(at: 1020).decks[3]?.coach?.crossfader)
        XCTAssertEqual(state.snapshot(at: 1020).decks[3]?.coach?.lineFader, 0.8)

        try deliver(rigSource(7, at: 1030, state: "stale"), to: &state)
        for deck in 1 ... 4 {
            XCTAssertNil(state.snapshot(at: 1030).decks[deck]?.coach?.crossfader)
        }
        try deliver(rigSource(8, at: 1040), to: &state)
        try deliver(rigDeck(9, at: 1050, with: ["coach": ["schema": "coach/1"]]), to: &state)
        XCTAssertNil(state.snapshot(at: 1050).decks[3]?.coach?.crossfader)
    }

    func testProducerFixturesPreservePlaybackProvenance() throws {
        let url = try XCTUnwrap(Bundle.module.url(
            forResource: "deck-state-v2.fixtures", withExtension: "json", subdirectory: "Fixtures"
        ))
        let fixture = try HubFrame.makeDecoder().decode([HubFrame].self, from: Data(contentsOf: url))
        var state = RigFeedState(phase: .open)
        for frame in fixture {
            switch frame.payload {
            case let .source(_, timing), let .deck(_, timing):
                state.receive(frame, at: timing.published)
                assertFixture(timing.sequence, session: timing.sessionId, state.snapshot(at: timing.published))
            case .tagAck, .ignored: break // Neither is a deck or source observation.
            case .incompatible: XCTFail("Pinned producer fixtures must be v2")
            }
        }
    }

    func testDiscoveryRequiresAValidSourceBaseline() throws {
        var state = RigFeedState(phase: .open, requestedAt: 5000, openedAt: 5010)
        try deliver(rigDeck(2, at: 5020), to: &state)
        try deliver(["schema": "deck-state/2", "type": "unsupported"], to: &state, now: 5020)
        XCTAssertEqual(state.snapshot(at: 6009).health, "Awaiting deck-state/2 baseline")
        let silent = state.snapshot(at: 6010)
        XCTAssertEqual(silent.health, "No deck-state/2 baseline")
        XCTAssertTrue(silent.deckReadings.isEmpty)
        XCTAssertNil(silent.decks[3]?.title)

        try deliver(rigSource(3, at: 6020, state: "unknown"), to: &state)
        let idle = state.snapshot(at: 6020)
        XCTAssertEqual(idle.health, "No telemetry")
        XCTAssertEqual(idle.source?.state, .unknown)
        XCTAssertNil(idle.decks[3]?.title)
    }

    func testLateJoinUsesFreshBaselineOfAlreadyPausedDeck() throws {
        var state = RigFeedState(phase: .open, requestedAt: 5000, openedAt: 5010)
        try deliver(rigSource(20, at: 5020), to: &state)
        let paused = rigDeck(21, at: 5020, deck: 4, elapsed: 32, with: [
            "state": "paused", "playing": false, "playing_source": "inferred",
            "title": "Already loaded", "observation_age_ms": 70
        ])
        try deliver(paused, to: &state, now: 5030)

        let joined = state.snapshot(at: 5030)
        XCTAssertTrue(joined.hasLiveDeckData)
        XCTAssertEqual(joined.decks[4]?.title, "Already loaded")
        XCTAssertEqual(joined.decks[4]?.elapsed, 32)
        XCTAssertEqual(joined.decks[4]?.playing, false)
        XCTAssertNil(joined.deckReadings[4]?.observedPlaying)
        XCTAssertEqual(joined.deckReadings[4]?.observationAgeMilliseconds, 80)
    }

    func testPreconnectionPlaybackIsNotDisplayedEvenWithinTransportLag() throws {
        var state = RigFeedState(phase: .open, requestedAt: 5010, openedAt: 5020)
        try deliver(rigSource(1, at: 5000), to: &state, now: 5020)
        try deliver(rigDeck(2, at: 5005), to: &state, now: 5020)
        let replayed = state.snapshot(at: 5020)
        XCTAssertEqual(replayed.health, "No telemetry")
        XCTAssertNil(replayed.source)
        XCTAssertNil(replayed.decks[3]?.title)
        XCTAssertTrue(replayed.deckReadings.isEmpty)

        try deliver(rigDeck(3, at: 5030, elapsed: 8), to: &state)
        let fresh = state.snapshot(at: 5030)
        XCTAssertEqual(fresh.decks[3]?.elapsed, 8)
        XCTAssertEqual(fresh.deckReadings[3]?.observedPlaying, true)
    }

    func testPauseSeekAndResumePreserveInferredPlaybackWithoutObservation() throws {
        var state = RigFeedState(phase: .open)
        try deliver(rigSource(1, at: 5000), to: &state)
        try deliver(rigDeck(2, at: 5010), to: &state)
        XCTAssertEqual(state.snapshot(at: 5010).deckReadings[3]?.observedPlaying, true)

        let paused: [String: Any] = ["state": "paused", "playing": false]
        try deliver(rigDeck(3, at: 5020, with: paused), to: &state)
        XCTAssertEqual(state.snapshot(at: 5020).decks[3]?.elapsed, 7)
        XCTAssertEqual(state.snapshot(at: 5020).deckReadings[3]?.observedPlaying, false)

        try deliver(rigDeck(4, at: 5030, elapsed: 2, with: paused), to: &state)
        XCTAssertEqual(state.snapshot(at: 5030).decks[3]?.elapsed, 2)
        XCTAssertEqual(state.snapshot(at: 5030).deckReadings[3]?.observedPlaying, false)

        try deliver(rigDeck(5, at: 5040, elapsed: 3, with: ["playing_source": "inferred"]), to: &state)
        let inferred = state.snapshot(at: 5040)
        XCTAssertNil(inferred.decks[3]?.notice)
        XCTAssertEqual(inferred.decks[3]?.title, "Fixture")
        XCTAssertEqual(inferred.decks[3]?.elapsed, 3)
        XCTAssertEqual(inferred.decks[3]?.playing, true)
        XCTAssertEqual(inferred.decks[3]?.playbackInferred, true)
        XCTAssertNil(inferred.deckReadings[3]?.observedPlaying)

        try deliver(rigDeck(6, at: 5050, elapsed: 4), to: &state)
        let resumed = state.snapshot(at: 5050)
        XCTAssertEqual(resumed.decks[3]?.elapsed, 4)
        XCTAssertEqual(resumed.decks[3]?.playbackInferred, false)
        XCTAssertEqual(resumed.deckReadings[3]?.observedPlaying, true)
    }

    func testLoadedDeckWithoutPlaybackSourceStillHasEstimatedTransport() throws {
        var state = RigFeedState(phase: .open)
        try deliver(rigSource(1, at: 5000), to: &state)
        var paused = rigDeck(2, at: 5010, with: ["state": "paused", "playing": false])
        paused.removeValue(forKey: "playing_source")
        try deliver(paused, to: &state)
        let readout = state.snapshot(at: 5010)
        XCTAssertTrue(readout.hasLiveDeckData)
        XCTAssertEqual(readout.decks[3]?.title, "Fixture")
        XCTAssertEqual(readout.decks[3]?.elapsed, 7)
        XCTAssertEqual(readout.decks[3]?.playing, false)
        XCTAssertEqual(readout.decks[3]?.playbackInferred, true)
        XCTAssertNil(readout.deckReadings[3]?.observedPlaying)
    }

    func testLoadingEjectAndReplacementDoNotRetainOldPlayback() throws {
        var state = RigFeedState(phase: .open)
        try deliver(rigSource(1, at: 5000), to: &state)
        try deliver(rigDeck(2, at: 5010), to: &state)
        XCTAssertEqual(state.snapshot(at: 5010).decks[3]?.title, "Fixture")

        let loading: [String: Any] = [
            "state": "unknown", "load_generation": 2, "loaded": NSNull(), "playing_source": "inferred"
        ]
        try deliver(rigDeck(3, at: 5020, with: loading), to: &state)
        let pending = state.snapshot(at: 5020)
        XCTAssertEqual(pending.decks[3]?.notice, "Deck state unknown")
        XCTAssertNil(pending.decks[3]?.title)
        XCTAssertEqual(pending.decks[3]?.playbackInferred, false)
        XCTAssertNil(pending.deckReadings[3]?.observedPlaying)

        let eject: [String: Any] = [
            "state": "unloaded", "load_generation": 2, "loaded": false, "playing_source": "inferred"
        ]
        try deliver(rigDeck(4, at: 5030, with: eject), to: &state)
        let ejected = state.snapshot(at: 5030)
        XCTAssertEqual(ejected.decks[3]?.notice, "No track loaded")
        XCTAssertNil(ejected.decks[3]?.elapsed)
        XCTAssertEqual(ejected.decks[3]?.playbackInferred, false)
        XCTAssertNil(ejected.deckReadings[3]?.observedPlaying)

        let replacement: [String: Any] = [
            "title": "Replacement", "load_generation": 3, "state": "paused", "playing": false,
            "playing_source": "inferred"
        ]
        try deliver(rigDeck(5, at: 5040, elapsed: 1, with: replacement), to: &state)
        try deliver(rigDeck(6, at: 5050, elapsed: 8, with: ["load_generation": 2]), to: &state)
        let replaced = state.snapshot(at: 5050)
        XCTAssertEqual(replaced.decks[3]?.title, "Replacement")
        XCTAssertEqual(replaced.decks[3]?.elapsed, 1)
        XCTAssertEqual(replaced.decks[3]?.playing, false)
        XCTAssertEqual(replaced.decks[3]?.playbackInferred, true)
        XCTAssertEqual(replaced.deckReadings[3]?.loadGeneration, 3)
        XCTAssertNil(replaced.deckReadings[3]?.observedPlaying)
    }

    func testOrderingIsPerDeckAndFencedBySessionAndLoad() throws {
        var state = RigFeedState(phase: .open)
        try deliver(rigSource(1, at: 5000), to: &state)
        try deliver(rigDeck(8, at: 5100, elapsed: 40, with: ["load_generation": 3]), to: &state)
        try deliver(rigDeck(5, at: 5050, deck: 4, elapsed: 12), to: &state, now: 5100)
        try deliver(rigDeck(7, at: 5110, elapsed: 1, with: ["load_generation": 3]), to: &state)
        try deliver(rigDeck(9, at: 5090, elapsed: 2, with: ["load_generation": 3]), to: &state, now: 5110)
        try deliver(rigDeck(10, at: 5120, elapsed: 3, with: ["load_generation": 2]), to: &state)
        let foreign = rigDeck(11, at: 5130, elapsed: 4, with: ["load_generation": 4, "session_id": otherRigSession])
        try deliver(foreign, to: &state)
        try deliver(rigSource(12, at: 5140, state: "stale", session: otherRigSession), to: &state)
        try deliver(rigDeck(13, at: 5170, elapsed: 5, with: ["load_generation": 4]), to: &state, now: 5150)
        let readout = state.snapshot(at: 5150)
        XCTAssertEqual(readout.decks[3]?.elapsed, 40)
        XCTAssertEqual(readout.decks[4]?.elapsed, 12)
        XCTAssertEqual(readout.deckReadings[3]?.loadGeneration, 3)
        XCTAssertEqual(readout.deckReadings[3]?.observationAgeMilliseconds, 50)
        XCTAssertEqual(readout.source?.sessionId, rigSession)
    }

    func testEjectAtSameGenerationCannotResurrectTrack() throws {
        var state = RigFeedState(phase: .open)
        try deliver(rigSource(1, at: 5000), to: &state)
        try deliver(rigDeck(2, at: 5010, with: ["load_generation": 3]), to: &state)
        let eject = rigDeck(3, at: 5060, with: ["load_generation": 3, "state": "unloaded", "loaded": false])
        try deliver(eject, to: &state, now: 5310)
        try deliver(rigDeck(4, at: 5320, with: ["load_generation": 3, "playing_source": "inferred"]), to: &state)
        let ejected = state.snapshot(at: 5320)
        XCTAssertNil(ejected.decks[3]?.title)
        XCTAssertNil(ejected.decks[3]?.elapsed)
        try deliver(rigDeck(5, at: 5330, elapsed: 6, with: ["load_generation": 4]), to: &state)
        XCTAssertEqual(state.snapshot(at: 5330).decks[3]?.elapsed, 6)
    }

    func testObservationAgeAndTransportLagAreIndependent() throws {
        var state = RigFeedState(phase: .open)
        try deliver(rigSource(1, at: 5000), to: &state)
        try deliver(rigDeck(2, at: 5100, with: ["observation_age_ms": 800]), to: &state, now: 5299)
        XCTAssertEqual(state.snapshot(at: 5299).decks[3]?.elapsed, 7)
        XCTAssertEqual(state.snapshot(at: 5300).decks[3]?.notice, "Deck telemetry stale")
        try deliver(rigDeck(3, at: 5101, deck: 4), to: &state, now: 5351)
        let delayed = state.snapshot(at: 5351)
        XCTAssertNil(delayed.decks[4]?.elapsed)
        XCTAssertEqual(delayed.health, "Live", "A fresh source does not make a stale deck fresh")
        XCTAssertEqual(state.snapshot(at: 6000).health, "No telemetry")
    }

    func testFreshDeckCannotKeepAnotherDecksPlaybackAlive() throws {
        var state = RigFeedState(phase: .open)
        try deliver(rigSource(1, at: 5000), to: &state)
        try deliver(rigDeck(2, at: 5010, with: ["playing_source": "inferred"]), to: &state)
        XCTAssertEqual(state.snapshot(at: 5010).decks[3]?.playbackInferred, true)
        try deliver(rigDeck(3, at: 6010, deck: 4), to: &state)
        let split = state.snapshot(at: 6010)
        XCTAssertEqual(split.health, "Live")
        XCTAssertEqual(split.decks[3]?.notice, "Deck telemetry stale")
        XCTAssertNil(split.decks[3]?.title)
        XCTAssertEqual(split.decks[3]?.playbackInferred, false)
        XCTAssertNil(split.deckReadings[3]?.observedPlaying)
        XCTAssertEqual(split.deckReadings[3]?.observationAgeMilliseconds, 1000)
        XCTAssertEqual(split.decks[4]?.elapsed, 7)
        XCTAssertEqual(split.deckReadings[4]?.observedPlaying, true)
        XCTAssertEqual(split.deckReadings[4]?.observationAgeMilliseconds, 0)

        try deliver(rigDeck(4, at: 6020, elapsed: 18, with: ["title": "Recovered"]), to: &state)
        let recovered = state.snapshot(at: 6020)
        XCTAssertEqual(recovered.decks[3]?.title, "Recovered")
        XCTAssertEqual(recovered.decks[3]?.elapsed, 18)
        XCTAssertEqual(recovered.deckReadings[3]?.observationAgeMilliseconds, 0)
        XCTAssertEqual(recovered.deckReadings[4]?.observationAgeMilliseconds, 10)
    }

    func testIncompatibleFramesRevokeReadingsAndBlockFurtherFramesOnSocket() throws {
        var state = RigFeedState(phase: .open)
        try deliver(rigSource(1, at: 5000), to: &state)
        try deliver(rigDeck(2, at: 5010), to: &state)
        try deliver(["schema": "deck-state/1"], to: &state, now: 5020)
        try deliver(rigSource(3, at: 5030), to: &state)
        try deliver(rigDeck(4, at: 5040), to: &state)
        let readout = state.snapshot(at: 5040)
        XCTAssertEqual(readout.health, "Incompatible deck-state feed")
        XCTAssertNil(readout.source)
        XCTAssertNil(readout.decks[3]?.title)
        XCTAssertTrue(readout.deckReadings.isEmpty)
    }

    func testTimesAreSafeForRenderingAndPositionCannotExceedDuration() throws {
        var state = RigFeedState(phase: .open)
        try deliver(rigSource(1, at: 5000), to: &state)
        let huge: [String: Any] = ["time": Double(Int.max), "duration": Double.greatestFiniteMagnitude]
        try deliver(rigDeck(2, at: 5010, with: huge), to: &state)
        XCTAssertNil(state.snapshot(at: 5010).decks[3]?.elapsed)
        XCTAssertNil(state.snapshot(at: 5010).decks[3]?.duration)
        try deliver(rigDeck(3, at: 5020, elapsed: 360), to: &state)
        XCTAssertNil(state.snapshot(at: 5020).decks[3]?.elapsed)
        XCTAssertEqual(state.snapshot(at: 5020).decks[3]?.duration, 300)
    }
}

extension RigFeedTests {
    @MainActor
    func testStaleTitleCannotProveLoadTargetOrPeerWitness() throws {
        var state = RigFeedState(phase: .open)
        try deliver(rigSource(1, at: 5000), to: &state)
        for deck in [1, 2, 4] {
            try deliver(rigDeck(UInt64(deck + 1), at: 5010, deck: deck, with: [
                "state": "unloaded", "loaded": false, "playing": false
            ]), to: &state)
        }
        try deliver(rigDeck(6, at: 5010, with: staleDeck(title: "Previous Title", trackID: "last-id")), to: &state)
        let snapshot = state.snapshot(at: 5010)
        XCTAssertEqual(snapshot.lastKnownTitles[3], "Previous Title")
        XCTAssertNil(snapshot.decks[3]?.title)
        XCTAssertNil(snapshot.deckReadings[3]?.trackID)
        XCTAssertThrowsError(try ProofPeers(deck: 3) { snapshot }) {
            XCTAssertEqual($0 as? RigProtectedLoad.Refusal, .deckStale)
        }
        XCTAssertThrowsError(try ProofPeers(deck: 2) { snapshot }) {
            XCTAssertEqual($0 as? RigProtectedLoad.Refusal, .peer(3, .stale))
        }
    }

    func staleDeck(title: String, trackID: String) -> [String: Any] {
        [
            "state": "stale", "loaded": NSNull(), "playing": NSNull(), "playing_source": NSNull(),
            "title": NSNull(), "artist": NSNull(), "duration": NSNull(), "time": NSNull(),
            "identity": "missing", "track_id": NSNull(), "observation_age_ms": 1000,
            "last_song": ["title": title, "artist": "Artist", "duration": 300, "track_id": trackID, "age_ms": 1000]
        ]
    }

    func testReplacementDisplaysEscapedLatin1WithoutChangingUnicodeOrUnknownEscapes() throws {
        var state = RigFeedState(phase: .open)
        try deliver(rigSource(1, at: 5000), to: &state)
        try deliver(rigDeck(2, at: 5010), to: &state)
        try deliver(rigDeck(3, at: 5020, with: [
            "load_generation": 2, "playing_source": "inferred",
            "title": #"\311 o Bonde"#, "artist": #"Beyonc\351 · 雪 · \999 · \3110"#
        ]), to: &state)
        let deck = state.snapshot(at: 5020).decks[3]
        XCTAssertEqual(deck?.title, "É o Bonde")
        XCTAssertEqual(deck?.artist, #"Beyoncé · 雪 · \999 · \3110"#)
        XCTAssertEqual(deck?.playbackInferred, true)
    }

    private func assertFixture(_ sequence: UInt64, session: String, _ readout: RigReadout) {
        let deck = readout.decks[4]
        switch sequence {
        case 1 where session == rigSession:
            XCTAssertEqual(readout.health, "No telemetry")
        case 8:
            XCTAssertEqual(deck?.title, "Écho – 雪")
            XCTAssertEqual(deck?.artist, "Artist")
            XCTAssertEqual(deck?.elapsed, 30)
            XCTAssertEqual(deck?.duration, 300)
            XCTAssertEqual(deck?.playing, false)
        case 11:
            XCTAssertNil(deck?.notice)
            XCTAssertEqual(deck?.title, "Écho – 雪")
            XCTAssertEqual(deck?.artist, "Artist")
            XCTAssertEqual(deck?.elapsed, 30.21)
            XCTAssertEqual(deck?.duration, 300)
            XCTAssertEqual(deck?.playing, true)
            XCTAssertEqual(deck?.playbackInferred, true)
            XCTAssertNil(readout.deckReadings[4]?.observedPlaying)
        case 13, 18:
            XCTAssertEqual(readout.decks[3]?.playing, true)
            XCTAssertEqual(deck?.notice, "Deck telemetry stale")
            XCTAssertEqual(readout.lastKnownTitles[4], "Écho – 雪")
        case 19, 26:
            XCTAssertEqual(deck?.notice, "Deck state unknown")
            XCTAssertNil(deck?.elapsed)
        case 20:
            XCTAssertEqual(readout.health, "No telemetry")
            XCTAssertNil(readout.decks[3]?.title)
        case 24:
            XCTAssertEqual(deck?.playing, true)
            XCTAssertEqual(deck?.elapsed, 34)
        case 25:
            XCTAssertEqual(deck?.notice, "No track loaded")
            XCTAssertNil(deck?.duration)
        default: break
        }
    }

    func deliver(_ object: [String: Any], to state: inout RigFeedState, now: Double? = nil) throws {
        let bytes = try JSONSerialization.data(withJSONObject: object)
        let frame = try HubFrame.makeDecoder().decode(HubFrame.self, from: bytes)
        let receipt = try now ?? XCTUnwrap(object["published_monotonic_ms"] as? Double)
        state.receive(frame, at: receipt)
    }
}
