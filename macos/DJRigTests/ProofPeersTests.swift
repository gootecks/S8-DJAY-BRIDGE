@testable import DJRig
import S8Views
import XCTest

@MainActor
final class ProofPeersTests: XCTestCase {
    /// djay 6 sends `playback/playing` only on load or eject (#301): a peer that has played is inferred.
    func testInferredPeersWitnessLoadAndStartingOneStillRefuses() throws {
        for playing in [false, true] {
            var state = RigFeedState(phase: .open)
            let decoder = HubFrame.makeDecoder()
            func receive(_ fields: [String: Any]) throws {
                let bytes = try JSONSerialization.data(withJSONObject: fields)
                try state.receive(decoder.decode(HubFrame.self, from: bytes), at: 5000)
            }
            func peerB(_ sequence: UInt64, moving: Bool) throws {
                try receive(rigDeck(sequence, at: 5000, deck: 2, with: [
                    "state": moving ? "playing" : "paused", "playing": moving, "playing_source": "inferred",
                    "title": "Duro", "identity": "resolved", "track_id": "track-2"
                ]))
            }
            try receive(rigSource(1, at: 5000))
            try receive(rigDeck(2, at: 5000, deck: 1, with: [
                "state": "unloaded", "loaded": false, "playing": NSNull(), "playing_source": NSNull()
            ]))
            try peerB(3, moving: playing)
            for (deck, title) in [(3, "Thistle"), (4, "La Noche 2")] {
                try receive(rigDeck(UInt64(deck + 1), at: 5000, deck: deck, with: [
                    "state": "paused", "playing": false,
                    "playing_source": deck == 4 ? "observed" : "inferred",
                    "title": title, "identity": "resolved", "track_id": "track-\(deck)"
                ]))
            }
            var snapshot = state.snapshot(at: 5000)
            let peers = try ProofPeers(deck: 1) { snapshot }
            XCTAssertEqual(peers.baseline[2]?.playing, playing)
            XCTAssertEqual(peers.baseline[3]?.playing, false)
            XCTAssertNil(peers.refusal())
            try peerB(6, moving: !playing)
            snapshot = state.snapshot(at: 5000)
            XCTAssertEqual(peers.refusal(), .peer(2, .changed))
        }
    }

    func testInferredPausedPeerThatMovesOrHasNoPlayReportRefuses() throws {
        var state = RigFeedState(phase: .open)
        let decoder = HubFrame.makeDecoder()
        func receive(_ fields: [String: Any]) throws {
            let bytes = try JSONSerialization.data(withJSONObject: fields)
            try state.receive(decoder.decode(HubFrame.self, from: bytes), at: 5000)
        }
        func peer(_ sequence: UInt64, deck: Int, elapsed: Double = 7, source: Any = "inferred") throws {
            try receive(rigDeck(sequence, at: 5000, deck: deck, elapsed: elapsed, with: [
                "state": "paused", "playing": false, "playing_source": source,
                "identity": "resolved", "track_id": "track-\(deck)"
            ]))
        }
        try receive(rigSource(1, at: 5000))
        try receive(rigDeck(2, at: 5000, deck: 1, with: [
            "state": "unloaded", "loaded": false, "playing": NSNull(), "playing_source": NSNull()
        ]))
        for deck in 2 ... 4 {
            try peer(UInt64(deck + 1), deck: deck)
        }
        var snapshot = state.snapshot(at: 5000)
        let peers = try ProofPeers(deck: 1) { snapshot }
        try peer(6, deck: 3, elapsed: 9)
        snapshot = state.snapshot(at: 5000)
        XCTAssertEqual(peers.refusal(), .peer(3, .changed))

        try peer(7, deck: 4, source: NSNull())
        snapshot = state.snapshot(at: 5000)
        XCTAssertThrowsError(try ProofPeers(deck: 1) { snapshot }) { error in
            XCTAssertEqual(error as? RigProtectedLoad.Refusal, .peer(4, .playUnobserved))
        }
    }

    func testContradictoryPeerEvidenceIsNotReportedAsAChangeOrEmptyDeck() throws {
        let initial = readout()
        for loaded in [true, false] {
            var readings = initial.deckReadings
            readings[3] = RigDeckReading(loadGeneration: 1, observationAgeMilliseconds: 0,
                                         hasLoadedTrack: loaded, observedPlaying: !loaded, loadUnknown: loaded)
            let snapshot = RigReadout(health: "Live", decks: initial.decks, source: initial.source,
                                      deckReadings: readings)
            XCTAssertThrowsError(try ProofPeers(deck: 2) { snapshot }) { error in
                XCTAssertEqual(error as? RigProtectedLoad.Refusal, .peer(3, loaded ? .identityUnknown : .emptyPlaying))
            }
        }
    }

    func testPeerRefusalIdentifiesDeckAtPressAndBeforeSend() throws {
        var snapshot = readout()
        let peers = try ProofPeers(deck: 2) { snapshot }
        let cases: [(RigReadout, RigProtectedLoad.PeerProblem)] = [
            (readout(track: nil), .identityUnknown),
            (readout(playing: nil), .playUnobserved),
            (readout(age: RigFeedState.maxObservationAge), .stale)
        ]
        for (invalid, problem) in cases {
            snapshot = invalid
            XCTAssertThrowsError(try ProofPeers(deck: 2) { invalid }) { error in
                XCTAssertEqual(error as? RigProtectedLoad.Refusal, .peer(3, problem))
            }
            XCTAssertEqual(peers.refusal(), .peer(3, problem))
            XCTAssertEqual(peers.receipt(for: BrowserTrack(id: "one", title: "Song")), .conflict)
        }
    }

    func testObservedPlayingPeerMayAdvanceWithoutChangingItsWitness() throws {
        var snapshot = readout(playing: true)
        let peers = try ProofPeers(deck: 2) { snapshot }
        snapshot = readout(playing: true, position: 2)
        XCTAssertNil(peers.refusal())
    }

    func testUnknownPeerWithoutAnObservationIsNotAnEmptyOrExpiredDeck() throws {
        let initial = readout()
        var readings = initial.deckReadings
        readings[3] = RigDeckReading(loadGeneration: 0, observationAgeMilliseconds: nil,
                                     hasLoadedTrack: false, observedPlaying: nil, loadUnknown: true)
        var decks = initial.decks
        decks[3] = DeckSnapshot(deck: 3, notice: "Deck state unknown")
        let cold = RigReadout(health: "Live", decks: decks, source: initial.source, deckReadings: readings)
        XCTAssertEqual(ProofPeers.unknownDecks(cold), "C")
        XCTAssertThrowsError(try ProofPeers(deck: 2) { cold }) { error in
            XCTAssertEqual(error as? RigProtectedLoad.Refusal, .restartUnknown("C"))
        }
        let expired = readout(age: RigFeedState.maxObservationAge)
        XCTAssertThrowsError(try ProofPeers(deck: 2) { expired }) { error in
            XCTAssertEqual(error as? RigProtectedLoad.Refusal, .peer(3, .stale))
        }
    }

    func testPeerSeekReloadOrSessionRestartCannotMatchBaseline() throws {
        var snapshot = readout()
        let peers = try ProofPeers(deck: 2) { snapshot }
        XCTAssertNil(peers.refusal())
        for changed in [readout(position: 1.1), readout(generation: 2), readout(session: otherRigSession)] {
            snapshot = changed
            XCTAssertNotNil(peers.refusal())
        }
    }

    func testSecondaryLoadNeedsNamedNewPausedGenerationAndStablePeers() throws {
        for deck in [3, 4] {
            var snapshot = secondaryReadout(deck)
            let peers = try ProofPeers(deck: deck) { snapshot }
            let track = BrowserTrack(id: "edit-37", title: "Song")
            XCTAssertNil(peers.refusal())
            let rejectedLoads: [(UInt64, Bool?)] = [(1, false), (2, nil), (2, true), (3, false)]
            for rejected in rejectedLoads {
                snapshot = secondaryReadout(deck, landed: rejected)
                XCTAssertNotEqual(peers.receipt(for: track), .confirmed)
            }
            snapshot = secondaryReadout(deck, landed: (2, false))
            XCTAssertEqual(peers.receipt(for: track), .confirmed)
            XCTAssertEqual(peers.receipt(for: BrowserTrack(id: "edit-23", title: "Song")), .conflict)
            XCTAssertEqual(peers.receipt(for: BrowserTrack(id: "edit-37", title: "Other")), .conflict)
            snapshot = secondaryReadout(deck, landed: (2, false), peerChanged: true)
            XCTAssertEqual(peers.receipt(for: track), .conflict)
        }
    }

    private func secondaryReadout(
        _ target: Int, landed: (UInt64, Bool?)? = nil, peerChanged: Bool = false
    ) -> RigReadout {
        var readings: [Int: RigDeckReading] = [:]
        var decks: [Int: DeckSnapshot] = [:]
        for deck in 1 ... 4 {
            if deck == target {
                readings[deck] = RigDeckReading(
                    loadGeneration: landed?.0 ?? 1, observationAgeMilliseconds: 0,
                    hasLoadedTrack: landed != nil, observedPlaying: landed?.1,
                    trackID: landed == nil ? nil : "edit-37"
                )
                if landed != nil {
                    decks[deck] = DeckSnapshot(deck: deck, title: "Song")
                }
            } else {
                readings[deck] = RigDeckReading(
                    loadGeneration: peerChanged && deck == target - 2 ? 2 : 1,
                    observationAgeMilliseconds: 0, hasLoadedTrack: true, observedPlaying: false,
                    trackID: "peer-\(deck)"
                )
                decks[deck] = DeckSnapshot(deck: deck, elapsed: 1)
            }
        }
        let source = RigSourceReading(sessionId: rigSession, state: .receiving, observationAgeMilliseconds: 0)
        return RigReadout(health: "Live", decks: decks, source: source, deckReadings: readings)
    }

    private func readout(
        track: String? = "one", playing: Bool? = false, age: Double = 1, position: Double = 1,
        generation: UInt64 = 1, session: String = rigSession
    ) -> RigReadout {
        let readings = Dictionary(uniqueKeysWithValues: [1, 2, 3, 4].map { number in
            let reading = RigDeckReading(
                loadGeneration: number == 3 ? generation : 1, observationAgeMilliseconds: number == 3 ? age : 1,
                hasLoadedTrack: number != 2, observedPlaying: number == 3 ? playing : false,
                trackID: number == 3 ? track : "peer"
            )
            return (number, reading)
        })
        let decks = Dictionary(uniqueKeysWithValues: readings.keys.map { number in
            (number, DeckSnapshot(deck: number, elapsed: number == 3 ? position : 1,
                                  playing: number == 3 && playing == true))
        })
        let source = RigSourceReading(sessionId: session, state: .receiving, observationAgeMilliseconds: 0)
        return RigReadout(health: "Live", decks: decks, source: source, deckReadings: readings)
    }
}
