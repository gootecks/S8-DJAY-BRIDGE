@testable import DJRig
import Foundation
@testable import S8Views
import XCTest

func replayHiddenDecks(_ name: String) throws -> [RigReadout] {
    let url = try XCTUnwrap(Bundle.module.url(
        forResource: name, withExtension: "json", subdirectory: "Fixtures/hidden-cd"
    ))
    let frames = try HubFrame.makeDecoder().decode([HubFrame].self, from: Data(contentsOf: url))
    var feed = RigFeedState(phase: .open)
    return try frames.map { frame in
        let clock: Double
        switch frame.payload {
        case let .deck(_, timing), let .source(_, timing): clock = timing.published
        case .tagAck, .ignored, .incompatible: throw CocoaError(.fileReadCorruptFile)
        }
        feed.receive(frame, at: clock)
        return feed.snapshot(at: clock)
    }
}

final class HiddenDeckReplayTests: XCTestCase {
    func testVisibleLoadsAndHiddenLateAttachDoNotProveRecordingIdentity() throws {
        for name in ["loads", "visible", "hidden"] {
            let state = try XCTUnwrap(replayHiddenDecks(name).last)
            for (deck, title) in [(3, "Voice North"), (4, "Voice South")] {
                XCTAssertEqual(state.decks[deck]?.title, title)
                XCTAssertEqual(state.freshReading(deck)?.observedPlaying, false)
                XCTAssertTrue(try XCTUnwrap(state.freshReading(deck)).hasLoadedTrack)
                XCTAssertNil(state.resolvedLoad(for: deck))
            }
        }
    }

    func testReceiverRestartLosesTitlesUntilSenderRefresh() throws {
        let warm = try XCTUnwrap(replayHiddenDecks("hidden").last)
        let restarted = try XCTUnwrap(replayHiddenDecks("restart").last)
        let refreshed = try XCTUnwrap(replayHiddenDecks("refresh").last)
        XCTAssertNotEqual(warm.source?.sessionId, restarted.source?.sessionId)
        XCTAssertEqual(restarted.source?.sessionId, refreshed.source?.sessionId)
        for deck in 1 ... 4 {
            XCTAssertNotNil(warm.decks[deck]?.title)
            XCTAssertEqual(restarted.freshReading(deck)?.loadUnknown, true)
            XCTAssertNil(restarted.resolvedLoad(for: deck))
            XCTAssertNil(restarted.decks[deck]?.title)
            XCTAssertNil(restarted.freshReading(deck)?.observedPlaying)
            XCTAssertEqual(refreshed.decks[deck]?.title, warm.decks[deck]?.title)
            XCTAssertEqual(refreshed.freshReading(deck)?.loadUnknown, false)
        }
    }

    func testEjectClearsOnlyTheNamedDeck() throws {
        let states = try replayHiddenDecks("eject")
        let first = try XCTUnwrap(states.dropLast().last)
        XCTAssertNil(first.decks[3]?.title)
        XCTAssertEqual(first.freshReading(3)?.hasLoadedTrack, false)
        XCTAssertEqual(first.freshReading(3)?.loadUnknown, false)
        XCTAssertEqual(first.decks[4]?.title, "Voice South")
        XCTAssertNil(states.last?.decks[4]?.title)
        XCTAssertEqual(states.last?.freshReading(4)?.hasLoadedTrack, false)
    }

    func testLosingDDoesNotExpireMovingC() throws {
        let states = try replayHiddenDecks("moving")
        let both = try XCTUnwrap(states.dropLast().last)
        let later = try XCTUnwrap(states.last)
        XCTAssertEqual(both.freshReading(4)?.observedPlaying, true)
        XCTAssertNotNil(both.decks[4]?.title)
        XCTAssertNil(later.freshReading(4))
        XCTAssertNil(later.decks[4]?.title)
        XCTAssertEqual(later.decks[4]?.notice, "Deck telemetry stale")
        XCTAssertEqual(later.freshReading(3)?.hasLoadedTrack, true)
        XCTAssertGreaterThan(try XCTUnwrap(later.decks[3]?.elapsed), try XCTUnwrap(both.decks[3]?.elapsed))
    }

    func testHiddenCueJumpsAndWrapsKeepTheSameVoiceLoaded() throws {
        let states = try replayHiddenDecks("hidden-actions")
        for (deck, title) in [(3, "Study North"), (4, "Study South")] {
            let seek = try XCTUnwrap(states.firstIndex { ($0.decks[deck]?.elapsed ?? 0) > 4.7 })
            let afterSeek = states.dropFirst(seek + 1)
            let jump = try XCTUnwrap(afterSeek.first { ($0.decks[deck]?.elapsed ?? 10) < 1.5 })
            XCTAssertEqual(jump.decks[deck]?.title, title)
            let wrap = try XCTUnwrap(zip(afterSeek, afterSeek.dropFirst()).first { before, after in
                before.freshReading(deck)?.observedPlaying == true &&
                    after.freshReading(deck)?.observedPlaying == true &&
                    (before.decks[deck]?.elapsed ?? 0) > 2.6 &&
                    (after.decks[deck]?.elapsed ?? 10) < 2.2
            })
            XCTAssertEqual(wrap.1.decks[deck]?.title, title)
            XCTAssertEqual(states.last?.freshReading(deck)?.observedPlaying, false)
        }
    }

    func testSpokenEndIsObservedPauseUnderMusicUntilSeparateEjects() throws {
        let states = try replayHiddenDecks("spoken-end")
        let ended = try XCTUnwrap(states.first {
            $0.decks[3]?.elapsed == 0 && $0.decks[4]?.elapsed == 0
        })
        XCTAssertEqual(ended.freshReading(1)?.observedPlaying, true)
        for (deck, title) in [(3, "Study North"), (4, "Study South")] {
            XCTAssertEqual(ended.freshReading(deck)?.observedPlaying, false)
            XCTAssertEqual(ended.decks[deck]?.title, title)
            XCTAssertTrue(try XCTUnwrap(ended.freshReading(deck)).hasLoadedTrack)
            XCTAssertNil(ended.resolvedLoad(for: deck))
            XCTAssertEqual(states.last?.freshReading(deck)?.hasLoadedTrack, false)
            XCTAssertNil(states.last?.decks[deck]?.title)
        }
    }

    func testDjayRelaunchDoesNotCarryTitlesAcrossStaleEjects() throws {
        let states = try replayHiddenDecks("djay-launch")
        let warm = try XCTUnwrap(states.first { $0.decks[4]?.title != nil })
        let recovered = try XCTUnwrap(states.last)
        for deck in 1 ... 4 {
            XCTAssertEqual(warm.decks[deck]?.title, "Music \(deck)")
            XCTAssertNil(recovered.decks[deck]?.title)
            XCTAssertNil(recovered.resolvedLoad(for: deck))
            XCTAssertEqual(recovered.freshReading(deck)?.loadUnknown, false)
            XCTAssertEqual(recovered.freshReading(deck)?.hasLoadedTrack, false)
            XCTAssertNil(recovered.freshReading(deck)?.observedPlaying)
        }
    }

    func testColdMotionDoesNotIdentifyTheTrackOrProvePause() throws {
        let state = try XCTUnwrap(replayHiddenDecks("cold").last)
        XCTAssertEqual(state.freshReading(3)?.startupTransport, .moving)
        for deck in 3 ... 4 {
            XCTAssertEqual(state.freshReading(deck)?.loadUnknown, true)
            XCTAssertNil(state.freshReading(deck)?.observedPlaying)
            XCTAssertNil(state.decks[deck]?.title)
        }
    }

    @MainActor
    func testProtectedLoadCannotUseWarmHiddenOrColdTransportAsEmptyEvidence() throws {
        let warm = try XCTUnwrap(replayHiddenDecks("hidden").last)
        let cold = try XCTUnwrap(replayHiddenDecks("restart").last)
        let dropped = try replayHiddenDecks("moving")
        let moving = try XCTUnwrap(dropped.dropLast().last)
        let stale = try XCTUnwrap(dropped.last)
        for deck in [3, 4] {
            assertRefusal(.occupied, deck: deck, snapshot: warm)
            assertRefusal(.restartUnknown("A/B/C/D"), deck: deck, snapshot: cold)
            assertRefusal(.playing, deck: deck, snapshot: moving)
        }
        assertRefusal(.deckStale, deck: 4, snapshot: stale)
    }

    @MainActor
    private func assertRefusal(
        _ refusal: RigProtectedLoad.Refusal, deck: Int, snapshot: RigReadout,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertThrowsError(try ProofPeers(deck: deck) { snapshot }, file: file, line: line) { error in
            XCTAssertEqual(error as? RigProtectedLoad.Refusal, refusal, file: file, line: line)
        }
    }

    @MainActor
    func testMusicViewKeepsPartnerCountdownButEndReplayCannotRearmVoiceDeck() throws {
        let states = try replayHiddenDecks("end")
        let nearEnd = try XCTUnwrap(states.first { ($0.decks[4]?.elapsed ?? 0) > 244.7 })
        let last = try XCTUnwrap(states.last)
        let workspace = RigWorkspace(defaults: makeWorkspaceDefaults(for: self))
        workspace.handle("S8_RIG deck right 4")
        workspace.handle("S8_RIG deck right 2")
        for page in [RigPage.deck, .browser] {
            let input = workspace.input(.right, decks: nearEnd.decks, page: page)
            XCTAssertEqual(input.deck.deck, 2)
            let clip = try XCTUnwrap(input.partner)
            XCTAssertEqual(clip.deck, 4)
            XCTAssertTrue(RigPageContent.timing(clip).ending)
        }
        assertRefusal(.playing, deck: 4, snapshot: nearEnd)
        assertRefusal(.occupied, deck: 4, snapshot: last)
    }

    func testReturnToZeroIsNotEjectionOrObservedPause() throws {
        let states = try replayHiddenDecks("end")
        let last = try XCTUnwrap(states.last)
        let nearEnd = try XCTUnwrap(states.first { ($0.decks[4]?.elapsed ?? 0) > 244.7 })
        XCTAssertGreaterThan(try XCTUnwrap(last.decks[2]?.elapsed), try XCTUnwrap(nearEnd.decks[2]?.elapsed))
        XCTAssertTrue(states.contains { $0.decks[4]?.elapsed == 0 && $0.decks[4]?.playing == true })
        XCTAssertEqual(last.decks[4]?.playing, false)
        XCTAssertEqual(last.freshReading(4)?.hasLoadedTrack, true)
        XCTAssertNil(last.freshReading(4)?.observedPlaying)
        XCTAssertEqual(last.decks[2]?.playing, true)
    }
}
