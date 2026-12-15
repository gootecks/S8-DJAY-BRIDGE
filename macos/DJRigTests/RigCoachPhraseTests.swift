@testable import DJRig
import Foundation
@testable import S8Views
import XCTest

final class RigCoachPhraseTests: XCTestCase {
    func testCoachSectionsDisappearWhenDeckTelemetryExpires() throws {
        var feed = RigFeedState(phase: .open)
        try receive(rigSource(1, at: 5000), at: 5000, in: &feed)
        let verse: [String: Any] = [
            "schema": "coach/1", "section": "Verse", "next": "Chorus", "bar_in": 6, "bars_to_next": 2,
            "bar": 22, "beat": 3, "drums": 0.8, "bass": 1, "harmonic": 1, "vocals": 0
        ]
        try receive(rigDeck(2, at: 5010, deck: 1, with: ["coach": verse]), at: 5010, in: &feed)
        let active = try XCTUnwrap(feed.snapshot(at: 5010).decks[1]?.coach)
        XCTAssertEqual(RigPageContent.phraseLines(active), ["Verse · Bar 6/7", "Next: Chorus · in 2 bars"])
        XCTAssertEqual(RigPageContent.phraseBlock(active), 5)

        let intro: [String: Any] = ["schema": "coach/1", "section": "Intro", "next": "Verse", "bar": 1]
        try receive(rigDeck(3, at: 6010, deck: 2, with: ["coach": intro]), at: 6010, in: &feed)
        let decks = feed.snapshot(at: 6010).decks
        XCTAssertNil(decks[1]?.coach)
        let ongoing = try XCTUnwrap(decks[2]?.coach)
        XCTAssertEqual(RigPageContent.phraseLines(ongoing), ["Intro · Deck bar 1", "Next: Verse"])
        XCTAssertNil(RigPageContent.phraseBlock(ongoing))
    }

    func testLongAndUnknownSectionsDoNotInventLength() {
        let long = DeckCoach(section: "Drop", next: "Break", barIn: 17, barsToNext: 1)
        XCTAssertEqual(RigPageContent.phraseLines(long), ["Drop · Bar 17/17", "Next: Break · in 1 bar"])
        XCTAssertEqual(RigPageContent.phraseBlock(long), 0)
        let unknown = DeckCoach(section: "Drop", barIn: 16)
        XCTAssertEqual(RigPageContent.phraseLines(unknown), ["Drop · Bar 16"])
        XCTAssertEqual(RigPageContent.phraseBlock(unknown), 15)
        let wide = DeckCoach(section: "Drop", next: "Break", barIn: Int.max, barsToNext: 2)
        XCTAssertEqual(RigPageContent.phraseLines(wide).first, "Drop · Bar \(Int.max)")
    }

    private func receive(_ record: [String: Any], at receipt: Double, in feed: inout RigFeedState) throws {
        let bytes = try JSONSerialization.data(withJSONObject: record)
        let frame = try HubFrame.makeDecoder().decode(HubFrame.self, from: bytes)
        feed.receive(frame, at: receipt)
    }
}
