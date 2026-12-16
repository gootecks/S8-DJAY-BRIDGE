@testable import DJRig
import S8Views
import XCTest

enum PracticeFixture {
    static func load() throws -> PracticeDocument {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: "practice", withExtension: "json", subdirectory: "Fixtures")
        )
        return try PracticeDocument.load(url)
    }

    static func live(_ bar: Int?, generation: UInt64 = 1) -> RigReadout {
        let deck = DeckSnapshot(deck: 1, title: "Live track", playing: true, coach: DeckCoach(bar: bar))
        let reading = RigDeckReading(
            loadGeneration: generation, observationAgeMilliseconds: 5, hasLoadedTrack: true, observedPlaying: true
        )
        return RigReadout(
            health: "Live", decks: [1: deck],
            source: RigSourceReading(sessionId: "live", state: .receiving, observationAgeMilliseconds: 5),
            deckReadings: [1: reading]
        )
    }
}

@MainActor
final class PracticeTests: XCTestCase {
    func testVersionOneAndCardRenderingData() throws {
        let document = try PracticeFixture.load()
        XCTAssertEqual(document.cards.map(\.kind), [.drill, .challenge, .postMix, .setPlan])
        XCTAssertEqual(document.cards[0].lines, [
            "Glass Horizon", "→ Paper Comet", "Target: Chorus · bar 1", "Move: Swap the bass on beat one"
        ])
        XCTAssertEqual(document.cards[1].lines.last, "Move: Bring in drums, then cut vocals")
        XCTAssertEqual(document.cards[2].lines, [
            "Glass Horizon", "→ Paper Comet", "Measured: A at bar 83 · B at bar 67"
        ])
        XCTAssertEqual(document.cards[3].lines, [
            "Next: Night Ferry", "Place: 4 of 12", "Deviation: One track ahead of plan"
        ])
    }

    func testRejectsUnknownMissingAndMalformedPracticeVersions() {
        for fields in ["", "\"schema\":1,", "\"schema\":null,", "\"schema\":\"practice/2\","] {
            let data = Data("{\(fields)\"cards\":[]}".utf8)
            XCTAssertThrowsError(try PracticeDocument.decode(data)) { error in
                XCTAssertEqual(error.localizedDescription, PracticeDocument.Failure.version.localizedDescription)
            }
        }
        let invalid = #"{"schema":"practice/1","cards":[{"kind":"postMix","from":"A","to":"B"}]}"#
        XCTAssertThrowsError(try PracticeDocument.decode(Data(invalid.utf8))) { error in
            XCTAssertEqual(error.localizedDescription, PracticeDocument.Failure.content.localizedDescription)
        }
    }

    func testPostMixExpiresAtEightKnownBarsOrOnLostClockOrReload() throws {
        let card = try PracticeFixture.load().cards[2]
        func presentation(_ bar: Int?) -> PracticePresentation {
            PracticePresentation(card: card, side: .left, deck: 1, readout: PracticeFixture.live(bar), now: 0)
        }
        let known = presentation(83)
        for delta in 1 ... 7 {
            XCTAssertFalse(known.expired(in: PracticeFixture.live(83 + delta), now: Double(delta * 3)))
        }
        XCTAssertTrue(known.expired(in: PracticeFixture.live(91), now: 24))
        XCTAssertTrue(presentation(nil).expired(in: nil, now: 8))
        XCTAssertTrue(presentation(83).expired(in: PracticeFixture.live(83), now: 8))
        XCTAssertTrue(presentation(83).expired(in: PracticeFixture.live(84, generation: 2), now: 1))
        XCTAssertTrue(presentation(83).expired(in: PracticeFixture.live(10), now: 1))
    }

    func testCardIsDeckOnlyAndDismissesWithoutChangingTransportOrListWarning() throws {
        let rig = try OperatorRig()
        defer { rig.teardown() }
        let workspace = rig.model.workspace
        let live = PracticeFixture.live(83)
        workspace.observe(live)
        workspace.show(.deck, on: .left)
        let card = try PracticeFixture.load().cards[2]
        let before = workspace.input(.left, decks: live.decks)
        workspace.showPractice(card, on: .left, at: 0)
        let shown = workspace.input(.left, decks: live.decks)
        XCTAssertEqual(shown.practice, card)
        XCTAssertEqual(shown.deck, before.deck)
        XCTAssertNil(workspace.input(.right, decks: live.decks).practice)
        workspace.handle("S8_CONTROL display_button left 3 down")
        XCTAssertEqual(workspace.input(.left, decks: live.decks), before)
        workspace.show(.browser, on: .left)
        workspace.requestProtectedLoad(on: .left)
        let warning = workspace.input(.left, decks: live.decks)
        XCTAssertTrue(warning.list?.message?.contains("load refused") == true)
        workspace.showPractice(card, on: .left, at: 1)
        XCTAssertEqual(workspace.input(.left, decks: live.decks), warning)
    }

    func testReplayUsesInjectedClockAtOneAndFourTimesAndRebasesAtTransitions() throws {
        var now = 0.0
        let replay = try XCTUnwrap(PracticeReplay(PracticeFixture.load(), clock: { now }))
        XCTAssertEqual(replay.preview(on: .left).replaySpeed, 1)
        now = 2.69
        replay.tick()
        XCTAssertEqual(replay.index, 0)
        now = 2.7
        replay.tick()
        XCTAssertEqual(replay.index, 1)
        replay.seek(to: 0)
        now = 3.7
        replay.changeSpeed(.fast)
        XCTAssertEqual(replay.preview(on: .right).replaySpeed, 4)
        now = 4.12
        replay.tick()
        XCTAssertEqual(replay.index, 0)
        now = 4.13
        replay.tick()
        XCTAssertEqual(replay.index, 1)
        now = 8
        replay.tick()
        XCTAssertTrue(replay.ended)
        replay.seek(to: 1)
        XCTAssertEqual(replay.preview(on: .right).deck.elapsed, 179.19696)
        now = 8.68
        replay.tick()
        XCTAssertTrue(replay.ended)
    }
}
