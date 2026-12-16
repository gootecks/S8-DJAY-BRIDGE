@testable import DJRig
import S8Views
import XCTest

@MainActor
final class ProofPeersTests: XCTestCase {
    func testUnresolvedInferredPlayingOrStalePeerInvalidatesWitness() {
        XCTAssertNil(ProofPeers.witnesses(readout(track: nil), excluding: 2))
        XCTAssertNil(ProofPeers.witnesses(readout(playing: nil), excluding: 2))
        XCTAssertNil(ProofPeers.witnesses(readout(age: RigFeedState.maxObservationAge), excluding: 2))
        XCTAssertEqual(ProofPeers.witnesses(readout(playing: true), excluding: 2),
                       ProofPeers.witnesses(readout(playing: true, position: 2), excluding: 2))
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
            XCTAssertEqual(error as? RigProtectedLoad.Refusal, .restartUnknown)
        }
        let expired = readout(age: RigFeedState.maxObservationAge)
        XCTAssertThrowsError(try ProofPeers(deck: 2) { expired }) { error in
            XCTAssertEqual(error as? RigProtectedLoad.Refusal, .deckStale)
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
            (number, DeckSnapshot(deck: number, elapsed: number == 3 ? position : 1, playing: false))
        })
        let source = RigSourceReading(sessionId: session, state: .receiving, observationAgeMilliseconds: age)
        return RigReadout(health: "Live", decks: decks, source: source, deckReadings: readings)
    }
}
