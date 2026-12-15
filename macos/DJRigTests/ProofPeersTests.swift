#if DEBUG
    @testable import DJRig
    import S8Views
    import XCTest

    final class ProofPeersTests: XCTestCase {
        func testUnresolvedInferredPlayingOrStalePeerInvalidatesWitness() {
            XCTAssertNil(ProofPeers.witnesses(readout(track: nil)))
            XCTAssertNil(ProofPeers.witnesses(readout(playing: nil)))
            XCTAssertNil(ProofPeers.witnesses(readout(playing: true)))
            XCTAssertNil(ProofPeers.witnesses(readout(age: RigFeedState.maxObservationAge)))
        }

        func testPeerSeekReloadOrSessionRestartCannotMatchBaseline() throws {
            let baseline = try XCTUnwrap(ProofPeers.witnesses(readout()))
            for changed in [readout(position: 1.1), readout(generation: 2), readout(session: otherRigSession)] {
                let next = try XCTUnwrap(ProofPeers.witnesses(changed))
                XCTAssertNotEqual(next["deckCState"], baseline["deckCState"])
            }
        }

        private func readout(
            track: String? = "one", playing: Bool? = false, age: Double = 1, position: Double = 1,
            generation: UInt64 = 1, session: String = rigSession
        ) -> RigReadout {
            let readings = Dictionary(uniqueKeysWithValues: [1, 3, 4].map { number in
                let reading = RigDeckReading(
                    loadGeneration: number == 3 ? generation : 1, observationAgeMilliseconds: number == 3 ? age : 1,
                    hasLoadedTrack: true, observedPlaying: number == 3 ? playing : false,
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
#endif
