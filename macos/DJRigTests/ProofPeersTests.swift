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

    func testPeerSeekReloadOrSessionRestartCannotMatchBaseline() throws {
        var snapshot = readout()
        let peers = try ProofPeers(deck: 2) { snapshot }
        XCTAssertTrue(peers.safeToLoad())
        for changed in [readout(position: 1.1), readout(generation: 2), readout(session: otherRigSession)] {
            snapshot = changed
            XCTAssertFalse(peers.safeToLoad())
        }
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
