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

    func testProducerPhraseLockUsesTheOrderedPairAndExpiresOnTheProducerClock() throws {
        let fixture = try phraseFixture(locked: true)
        var feed = try phraseFeed(before: fixture)
        try receive(fixture.record, at: fixture.published + 40, in: &feed)
        let expires = fixture.published + 150 - fixture.age
        let fresh = feed.snapshot(at: expires - 1)
        XCTAssertEqual(fresh.phraseLock(incoming: 2, reference: 1, at: expires - 1), .locked)
        XCTAssertNil(fresh.phraseLock(incoming: 1, reference: 2, at: expires - 1))
        XCTAssertNil(fresh.phraseLock(incoming: 2, reference: 3, at: expires - 1))
        XCTAssertNil(fresh.phraseLock(incoming: 2, reference: 1, at: expires))
        XCTAssertTrue(feed.snapshot(at: expires).phraseLocks.isEmpty)
        XCTAssertEqual(feed.snapshot(at: expires).decks[2]?.playing, true)
    }

    func testProducerOffsetAndNegativeOffsetAreNotLocks() throws {
        let fixture = try phraseFixture(locked: false)
        var feed = try phraseFeed(before: fixture)
        try receive(fixture.record, at: fixture.published, in: &feed)
        XCTAssertEqual(feed.snapshot(at: fixture.published).phraseLocks.first?.presentation, .offset(0.5))

        var record = fixture.record
        var pair = fixture.pair
        pair["offset_beats"] = -0.5
        record["phrase_lock"] = [pair]
        feed = try phraseFeed(before: fixture)
        try receive(record, at: fixture.published, in: &feed)
        XCTAssertEqual(feed.snapshot(at: fixture.published).phraseLocks.first?.presentation, .offset(-0.5))
    }

    func testMalformedMismatchedAndStalePhraseDataPreserveTheDeckFrame() throws {
        let fixture = try phraseFixture(locked: true)
        let edits: [[String: Any]] = [
            ["reference_load_generation": 2], ["incoming_load_generation": 2], ["incoming_deck": 3],
            ["age_ms": 150], ["age_ms": -1], ["offset_beats": "bad"], ["offset_beats": 0.5], ["locked": false]
        ]
        let malformed: [Any] = edits.map { [fixture.pair.merging($0) { _, new in new }] } + ["not an array"]
        for phrase in malformed {
            var record = fixture.record
            record["phrase_lock"] = phrase
            var feed = try phraseFeed(before: fixture)
            try receive(record, at: fixture.published, in: &feed)
            let snapshot = feed.snapshot(at: fixture.published)
            XCTAssertTrue(snapshot.phraseLocks.isEmpty)
            XCTAssertEqual(snapshot.decks[2]?.title, "Incoming")
        }

        var staleReference = try phraseFeed(before: fixture, reference: ["observation_age_ms": 1000])
        try receive(fixture.record, at: fixture.published, in: &staleReference)
        XCTAssertTrue(staleReference.snapshot(at: fixture.published).phraseLocks.isEmpty)

        var delayed = try phraseFeed(before: fixture)
        let expiry = fixture.published + 150 - fixture.age
        try receive(fixture.record, at: expiry, in: &delayed)
        XCTAssertTrue(delayed.snapshot(at: expiry).phraseLocks.isEmpty)
        XCTAssertEqual(delayed.snapshot(at: expiry).decks[2]?.title, "Incoming")
    }

    func testNewFramesRevokePhraseEvidenceWithoutWaitingForExpiry() throws {
        let fixture = try phraseFixture(locked: true)
        var feed = try phraseFeed(before: fixture)
        try receive(fixture.record, at: fixture.published, in: &feed)
        let time = fixture.published + 1

        var missing = feed
        var frame = fixture.record
        frame["sequence"] = fixture.sequence + 1
        frame["published_monotonic_ms"] = time
        frame.removeValue(forKey: "phrase_lock")
        try receive(frame, at: time, in: &missing)
        XCTAssertTrue(missing.snapshot(at: time).phraseLocks.isEmpty)

        let seek = referenceFrame(fixture.sequence + 1, at: time, edits: ["transition": "seek"])
        try receive(seek, at: time, in: &feed)
        XCTAssertTrue(feed.snapshot(at: time).phraseLocks.isEmpty)
        try receive(referenceFrame(fixture.sequence + 2, at: time + 1), at: time + 1, in: &feed)
        XCTAssertTrue(feed.snapshot(at: time + 1).phraseLocks.isEmpty)
        frame["sequence"] = fixture.sequence + 3
        frame["published_monotonic_ms"] = time + 2
        frame["phrase_lock"] = [fixture.pair]
        try receive(frame, at: time + 2, in: &feed)
        XCTAssertEqual(feed.snapshot(at: time + 2).phraseLocks.first?.presentation, .locked)

        let pause = referenceFrame(fixture.sequence + 4, at: time + 3, edits: ["state": "paused", "playing": false])
        try receive(pause, at: time + 3, in: &feed)
        XCTAssertTrue(feed.snapshot(at: time + 3).phraseLocks.isEmpty)
        try receive(referenceFrame(fixture.sequence + 5, at: time + 4), at: time + 4, in: &feed)
        XCTAssertTrue(feed.snapshot(at: time + 4).phraseLocks.isEmpty)
    }

    private struct PhraseFixture {
        let record: [String: Any]
        let pair: [String: Any]
        let published: Double
        let age: Double
        let sequence: Int
    }

    private func phraseFixture(locked: Bool) throws -> PhraseFixture {
        let url = try XCTUnwrap(Bundle.module.url(
            forResource: "deck-state-v2.fixtures", withExtension: "json", subdirectory: "Fixtures"
        ))
        let records = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: Any]])
        for record in records {
            guard let pair = (record["phrase_lock"] as? [[String: Any]])?.first,
                  pair["locked"] as? Bool == locked
            else { continue }
            return try PhraseFixture(
                record: record, pair: pair, published: XCTUnwrap(record["published_monotonic_ms"] as? Double),
                age: XCTUnwrap(pair["age_ms"] as? Double), sequence: XCTUnwrap(record["sequence"] as? Int)
            )
        }
        throw XCTUnwrapError.missingPair
    }

    private enum XCTUnwrapError: Error { case missingPair }

    private func phraseFeed(before fixture: PhraseFixture, reference: [String: Any] = [:]) throws -> RigFeedState {
        var feed = RigFeedState(phase: .open)
        let time = fixture.published - 1
        try receive(rigSource(1, at: time, session: otherRigSession), at: time, in: &feed)
        try receive(referenceFrame(2, at: time, edits: reference), at: time, in: &feed)
        return feed
    }

    private func referenceFrame(_ sequence: Int, at time: Double, edits: [String: Any] = [:]) -> [String: Any] {
        rigDeck(UInt64(sequence), at: time, deck: 1, with: [
            "session_id": otherRigSession, "transition": "motion", "loop_active": false
        ].merging(edits) { _, new in new })
    }

    private func receive(_ record: [String: Any], at receipt: Double, in feed: inout RigFeedState) throws {
        let bytes = try JSONSerialization.data(withJSONObject: record)
        let frame = try HubFrame.makeDecoder().decode(HubFrame.self, from: bytes)
        feed.receive(frame, at: receipt)
    }
}
