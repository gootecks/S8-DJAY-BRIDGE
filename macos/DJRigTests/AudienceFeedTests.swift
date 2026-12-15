@testable import DJRig
import S8Views
import XCTest

final class AudienceFeedTests: XCTestCase {
    private func reading(
        loaded: Bool = true, playing: Bool? = true, age: Double = 100, unknown: Bool = false
    ) -> RigDeckReading {
        RigDeckReading(
            loadGeneration: 1, observationAgeMilliseconds: age, hasLoadedTrack: loaded, observedPlaying: playing,
            loadUnknown: unknown
        )
    }

    private func readout(
        _ readings: [Int: RigDeckReading], titles: [Int: String] = [:], artist: String? = "Artist",
        health: String = "Live", fillEmptyDecks: Bool = true
    ) -> RigReadout {
        var decks: [Int: DeckSnapshot] = [:]
        for number in 1 ... 4 {
            let title = titles[number]
            decks[number] = DeckSnapshot(deck: number, title: title, artist: title == nil ? nil : artist)
        }
        var deckReadings = readings
        if fillEmptyDecks {
            for deck in 1 ... 4 where deckReadings[deck] == nil {
                deckReadings[deck] = reading(loaded: false, playing: nil)
            }
        }
        return RigReadout(
            health: health, decks: decks,
            source: RigSourceReading(sessionId: "session", state: .receiving, observationAgeMilliseconds: 50),
            deckReadings: deckReadings
        )
    }

    private func track(_ readout: RigReadout, sampled: TimeInterval = 10, now: TimeInterval = 10) -> PublicTrack? {
        AudienceFeed.track(readout: readout, sampledAt: sampled, now: now)
    }

    func testOnePlayingDeckIsPublishedAndAnIdleLoadedDeckIsIgnored() {
        let rig = readout([1: reading(playing: false), 2: reading()], titles: [1: "Quiet", 2: "Loud"])
        XCTAssertEqual(track(rig), PublicTrack(title: "Loud", artist: "Artist"))
    }

    func testTwoPlayingDecksNeverMixTracks() {
        let rig = readout([1: reading(), 2: reading()], titles: [1: "One", 2: "Two"])
        XCTAssertNil(track(rig))
    }

    func testAStaleOrUnknownLoadedDeckMakesThePlayingDeckAmbiguous() {
        let stale = readout([1: reading(age: 60000), 2: reading()], titles: [1: "One", 2: "Two"])
        XCTAssertNil(track(stale))
        let unknown = readout([1: reading(playing: nil, unknown: true), 2: reading()], titles: [1: "One", 2: "Two"])
        XCTAssertNil(track(unknown))
    }

    func testAnEmptyDeckDoesNotBlockTheOnlyPlayingDeck() {
        let rig = readout([1: reading(loaded: false, playing: nil), 2: reading()], titles: [2: "Loud"])
        XCTAssertEqual(track(rig)?.title, "Loud")
    }

    func testMissingOrStaleEmptyDeckMakesThePlayingDeckAmbiguous() {
        let missing = readout([2: reading()], titles: [2: "Loud"], fillEmptyDecks: false)
        XCTAssertNil(track(missing))
        let oldEmpty = readout([1: reading(loaded: false, playing: nil, age: 900), 2: reading()], titles: [2: "Loud"])
        XCTAssertEqual(track(oldEmpty, now: 10.05)?.title, "Loud")
        XCTAssertNil(track(oldEmpty, now: 10.2), "a previously empty deck is no longer confirmed empty")
    }

    func testStaleInferredOrOfflineReadingsPublishNothing() {
        let live = readout([2: reading()], titles: [2: "Loud"])
        XCTAssertNotNil(track(live))
        XCTAssertNil(track(live, sampled: 10, now: 20), "time since the sample counts against freshness")
        XCTAssertNil(AudienceFeed.track(readout: live, sampledAt: nil, now: 10))
        XCTAssertNil(track(readout([2: reading(playing: nil)], titles: [2: "Loud"])), "inferred is not confirmed")
        XCTAssertNil(track(readout([2: reading()], titles: [2: "Loud"], health: "No telemetry")))
        XCTAssertNil(track(readout([2: reading()], titles: [:])), "no title means no Now Playing")
    }

    func testMachineSpecificTextIsNeverPublic() {
        let paths = [
            "/Users/dj/Music/a.mp3", "~/Music/x", "file:///tmp/x", "https://example.com/a", "C:\\Music\\a",
            "Volumes/x/Users/y /Users/y", "song.mp3", "Mix.FLAC", "Loading (/tmp/private-mix)",
            "Opening “session 2.flac”", "Listen at www.example.com", "Music/Set/private-mix", "Path: D:\\Music\\Artist"
        ]
        for text in paths {
            XCTAssertNil(AudienceFeed.clean(text), text)
        }
        let rig = readout([2: reading()], titles: [2: "Fine Title"], artist: "/Volumes/Drive/artist")
        XCTAssertEqual(track(rig), PublicTrack(title: "Fine Title", artist: ""))
        XCTAssertNil(track(readout([2: reading()], titles: [2: "/Users/dj/song"])))
    }

    func testControlAndFormatCharactersAreStrippedAndLengthIsBounded() {
        XCTAssertEqual(AudienceFeed.clean("  A\u{0}B\n\tC\u{202E}D\u{200B}E  "), "A B C D E")
        XCTAssertNil(AudienceFeed.clean("\u{7}\u{202E}  "))
        XCTAssertEqual(AudienceFeed.clean("AC/DC"), "AC/DC")
        let long = AudienceFeed.clean(String(repeating: "x", count: 500))
        XCTAssertEqual(long?.count, AudienceFeed.maxLength)
    }
}
