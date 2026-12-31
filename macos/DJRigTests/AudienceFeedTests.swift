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
        health: String = "Live", fillEmptyDecks: Bool = true, mix: [Int: DeckCoach] = [:]
    ) -> RigReadout {
        var decks: [Int: DeckSnapshot] = [:]
        for number in 1 ... 4 {
            let title = titles[number]
            let state = readings[number]
            let playing = (state?.transportPlaying ?? state?.observedPlaying) == true
            decks[number] = DeckSnapshot(
                deck: number, title: title, artist: title == nil ? nil : artist, playing: playing,
                playbackInferred: state?.observedPlaying == nil,
                coach: mix[number] ?? DeckCoach(lineFader: 1, bass: 1, audible: playing)
            )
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

    private func tracks(
        _ readout: RigReadout, sampled: TimeInterval = 10, now: TimeInterval = 10,
        routes: [Int: AudienceRoute] = [1: .through, 2: .through]
    ) -> [PublicTrack] {
        let selection = AudienceFeed.selection(readout: readout, sampledAt: sampled, now: now, routes: routes)
        return selection?.layers.map(\.track) ?? []
    }

    private func track(_ readout: RigReadout, sampled: TimeInterval = 10, now: TimeInterval = 10) -> PublicTrack? {
        tracks(readout, sampled: sampled, now: now).first
    }

    func testOnePlayingDeckIsPublishedAndAnIdleLoadedDeckIsIgnored() {
        let rig = readout([1: reading(playing: false), 2: reading()], titles: [1: "Quiet", 2: "Loud"])
        XCTAssertEqual(track(rig), PublicTrack(title: "Loud", artist: "Artist", deck: 2))
    }

    func testMotionNeedsMixEvidenceAndTheHeadphoneDeckIsNeverPublished() throws {
        var moving = reading(playing: nil)
        moving.transportPlaying = true
        let cue = DeckCoach(lineFader: 0, bass: 1, audible: false)
        let onAir = DeckCoach(lineFader: 0.8, audible: true)
        let titles = [1: "Air", 2: "Headphones"]
        let live = readout([1: moving, 2: reading()], titles: titles, mix: [1: onAir, 2: cue])
        XCTAssertEqual(track(live)?.title, "Air")
        XCTAssertNil(track(readout([2: moving], titles: titles, mix: [2: DeckCoach(lineFader: 0.8, audible: false)])))
        let malformedStem = try HubFrame.makeDecoder().decode(
            DeckCoach.self, from: Data(#"{"schema":"coach/1","line_fader":0.8,"audible":true,"vocals":-1}"#.utf8)
        )
        for unconfirmed in try [
            DeckCoach(), DeckCoach(bass: 1, audible: true),
            DeckCoach(lineFader: 0, bass: 1, audible: true),
            DeckCoach(lineFader: 1, bass: 0, audible: true),
            malformedStem,
            HubFrame.makeDecoder().decode(
                DeckCoach.self,
                from: Data(#"{"schema":"coach/1","line_fader":0.8,"vocals":1,"stem_routing_blocked":true}"#.utf8)
            )
        ] {
            XCTAssertNil(track(readout([1: moving], titles: titles, mix: [1: unconfirmed])))
            let pair = readout([1: moving, 2: reading()], titles: titles, mix: [2: unconfirmed])
            XCTAssertEqual(track(pair)?.title, "Air")
        }
    }

    func testIndependentChannelRidesAtCenterAndCenterDrift() {
        for (position, leftGain, rightGain) in [(0.49, 1.0, 0.98), (0.5, 1.0, 1.0), (0.51, 0.98, 1.0)] {
            for (left, right) in [(0.0, 1.0), (0.02, 0.8), (0.5, 0.4), (1.0, 0.02), (0.5, 0), (0, 1)] {
                let rig = readout([1: reading(), 2: reading()], titles: [1: "One", 2: "Two"], mix: [
                    1: DeckCoach(lineFader: left, bass: 1, crossfader: position),
                    2: DeckCoach(lineFader: right, bass: 1, crossfader: position)
                ])
                let layers = tracks(rig, routes: [1: .left, 2: .right])
                let expected = [(1, left, left * leftGain), (2, right, right * rightGain)].filter { $0.2 > 0 }
                XCTAssertEqual(layers.compactMap(\.deck), expected.map(\.0))
                for (layer, sample) in zip(layers, expected) {
                    XCTAssertEqual(layer.lineFader, sample.1)
                    XCTAssertEqual(layer.weight, sample.2, accuracy: 1e-12)
                }
            }
        }
    }

    func testCrossfaderSweepEndpointsAndFastCutsKeepThroughUnchanged() {
        let trace = [
            (0.0, [1, 4], [1.0, 0.7]), (0.25, [1, 3, 4], [1, 0.3, 0.7]),
            (0.5, [1, 3, 4], [1, 0.6, 0.7]), (0.75, [1, 3, 4], [0.5, 0.6, 0.7]),
            (1.0, [3, 4], [0.6, 0.7]), (0.0, [1, 4], [1, 0.7]), (1.0, [3, 4], [0.6, 0.7])
        ]
        for (position, decks, weights) in trace {
            let rig = readout(
                [1: reading(), 2: reading(), 3: reading(), 4: reading()],
                titles: [1: "One", 2: "Unassigned", 3: "Three", 4: "Four"], mix: [
                    1: DeckCoach(lineFader: 1, crossfader: position),
                    3: DeckCoach(lineFader: 0.6, crossfader: position),
                    4: DeckCoach(lineFader: 0.7)
                ]
            )
            let layers = tracks(rig, routes: [1: .left, 3: .right, 4: .through])
            XCTAssertEqual(layers.compactMap(\.deck), decks)
            XCTAssertEqual(layers.map(\.weight), weights)
            let positions = [1: 1.0, 3: 0.6, 4: 0.7]
            XCTAssertEqual(layers.map(\.lineFader), decks.compactMap { positions[$0] })
        }
    }

    func testAllFourDecksUseDefaultCurveAndThroughRemainsIndependentDuringCuts() {
        let routes = AudienceRoute.decode([
            "DJMasterCrossfadeStyle": 1, "DJCrossfadeAssignment1": 1, "DJCrossfadeAssignment2": 2,
            "DJCrossfadeAssignment3": 0, "DJCrossfadeAssignment4": 0
        ])
        let decks = [1: reading(), 2: reading(), 3: reading(), 4: reading()]
        let titles = [1: "One", 2: "Two", 3: "Three", 4: "Four"]
        let samples = [
            (0.75, [1, 2, 3, 4], [0.375, 0.5, 0.5, 0.25]),
            (1.0, [2, 3, 4], [0.5, 0.5, 0.25]),
            (0.0, [1, 3, 4], [0.75, 0.5, 0.25]),
            (0.75, [1, 2, 3, 4], [0.375, 0.5, 0.5, 0.25])
        ]
        for (crossfader, expectedDecks, gains) in samples {
            let rig = readout(decks, titles: titles, mix: [
                1: DeckCoach(lineFader: 0.75, crossfader: crossfader),
                2: DeckCoach(lineFader: 0.5, crossfader: crossfader),
                3: DeckCoach(lineFader: 0.5),
                4: DeckCoach(lineFader: 0.25, crossfader: crossfader)
            ])
            let layers = tracks(rig, routes: routes)
            XCTAssertEqual(layers.compactMap(\.deck), expectedDecks)
            XCTAssertEqual(layers.map(\.weight), gains)
            let positions = [1: 0.75, 2: 0.5, 3: 0.5, 4: 0.25]
            XCTAssertEqual(layers.map(\.lineFader), expectedDecks.compactMap { positions[$0] })
        }

        let mixed = readout([1: reading(), 2: reading(), 3: reading(age: 900), 4: reading()], titles: titles, mix: [
            1: DeckCoach(lineFader: 0.75, crossfader: 0.75),
            2: DeckCoach(lineFader: 0.5, audible: false, crossfader: 0.75),
            3: DeckCoach(lineFader: 0.5),
            4: DeckCoach(lineFader: 0.25)
        ])
        XCTAssertEqual(tracks(mixed, now: 10.2, routes: routes).compactMap(\.deck), [1, 4])
    }

    func testMissingCrossfaderDoesNotFallBackToLegacyAudible() throws {
        let invalid = try HubFrame.makeDecoder().decode(
            DeckCoach.self, from: Data(#"{"schema":"coach/1","line_fader":0.9,"crossfader":1.1,"audible":true}"#.utf8)
        )
        for coach in [DeckCoach(lineFader: 0.9, audible: true), invalid] {
            let rig = readout([1: reading()], titles: [1: "One"], mix: [1: coach])
            XCTAssertTrue(tracks(rig, routes: [1: .left]).isEmpty)
            XCTAssertTrue(tracks(rig, routes: [1: .right]).isEmpty)
            XCTAssertTrue(tracks(rig, routes: [:]).isEmpty)
            XCTAssertEqual(tracks(rig, routes: [1: .through]).first?.weight, 0.9)
        }
    }

    func testExplicitClosedFaderVetoesJitterEvenOnAPassingRoute() {
        let coach = DeckCoach(lineFader: 0.008, audible: false, crossfader: 0.5)
        let rig = readout([1: reading()], titles: [1: "Cue"], mix: [1: coach])
        XCTAssertTrue(tracks(rig, routes: [1: .left]).isEmpty)
        XCTAssertTrue(tracks(rig, routes: [1: .through]).isEmpty)
    }

    func testAStaleOrUnknownLoadedDeckDoesNotSuppressAnotherDeck() {
        let stale = readout([1: reading(age: 60000), 2: reading()], titles: [1: "One", 2: "Two"])
        XCTAssertEqual(tracks(stale).map(\.title), ["Two"])
        let unknown = readout([1: reading(playing: nil, unknown: true), 2: reading()], titles: [1: "One", 2: "Two"])
        XCTAssertEqual(tracks(unknown).map(\.title), ["Two"])
    }

    func testAnEmptyDeckDoesNotBlockTheOnlyPlayingDeck() {
        let rig = readout([1: reading(loaded: false, playing: nil), 2: reading()], titles: [2: "Loud"])
        XCTAssertEqual(track(rig)?.title, "Loud")
    }

    func testMissingOrStaleEmptyDeckDoesNotSuppressAnotherDeck() {
        let missing = readout([2: reading()], titles: [2: "Loud"], fillEmptyDecks: false)
        XCTAssertEqual(track(missing)?.title, "Loud")
        let oldEmpty = readout([1: reading(loaded: false, playing: nil, age: 900), 2: reading()], titles: [2: "Loud"])
        XCTAssertEqual(track(oldEmpty, now: 10.2)?.title, "Loud")
    }

    func testStaleInferredOrOfflineReadingsPublishNothing() {
        let live = readout([2: reading()], titles: [2: "Loud"])
        XCTAssertNotNil(track(live))
        XCTAssertNil(track(live, sampled: 10, now: 20), "time since the sample counts against freshness")
        XCTAssertNil(AudienceFeed.selection(readout: live, sampledAt: nil, now: 10, routes: [2: .through]))
        XCTAssertNil(track(live, sampled: 11, now: 10))
        XCTAssertNil(track(readout([2: reading(playing: nil)], titles: [2: "Loud"])), "transport unknown")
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
        XCTAssertEqual(track(rig), PublicTrack(title: "Fine Title", artist: "", deck: 2))
        XCTAssertNil(track(readout([2: reading()], titles: [2: "/Users/dj/song"])))
    }

    func testSanitizingCompanionsPromotesTheFirstSafeLayerAndPreservesTheirMix() throws {
        let unsafe = PublicTrack(title: "cover.wav", artist: "Hidden", weight: 0.2, deck: 1, companions: [
            PublicTrack(title: "  First  ", artist: "file:///secret", weight: 0.3, deck: 2, lineFader: 0.6),
            PublicTrack(title: "/private/second", artist: "Other", weight: 0.4, deck: 3),
            PublicTrack(title: "Another", artist: "Public", weight: 0.7, deck: 4)
        ])
        let clean = try XCTUnwrap(AudienceFeed.clean(track: unsafe, limit: 80))
        XCTAssertEqual(clean.title, "First")
        XCTAssertEqual(clean.artist, "")
        XCTAssertEqual(clean.deck, 2)
        XCTAssertEqual(clean.weight, 0.3)
        XCTAssertEqual(clean.lineFader, 0.6)
        XCTAssertEqual(clean.companions, [PublicTrack(title: "Another", artist: "Public", weight: 0.7, deck: 4)])
    }

    @MainActor
    func testArtistCanBeSharedIndependentlyForAResolvedLoadWithAnUnsafeTitle() {
        var identified = reading()
        identified.trackID = "fixture"
        let rig = readout([2: identified], titles: [2: "track.wav"], artist: "  Artist  ")
        let playback = AudiencePlayback { _ in nil }
        playback.update(AudienceFeed.selection(readout: rig, sampledAt: 10, now: 10, routes: [2: .through]))
        defer { playback.update(nil) }

        XCTAssertNil(playback.current(sharing: false, at: 10))
        let publicTrack = AudienceFeed.clean(track: playback.current(sharing: true, at: 10), limit: 80)
        XCTAssertEqual(publicTrack, PublicTrack(title: "", artist: "Artist", deck: 2))
        XCTAssertNil(playback.current(sharing: true, at: 11))
    }

    func testFileSchemeNeedsABoundaryEvenWhenInvisibleScalarsObscureIt() {
        XCTAssertEqual(AudienceFeed.clean("Profile: Live"), "Profile: Live")
        XCTAssertEqual(AudienceFeed.clean("vol.alt"), "vol.alt")
        for value in ["Notes (file:relative)", "source=FiLe:relative", "fi\u{200C}le:relative", "www\u{200D}.example"] {
            XCTAssertNil(AudienceFeed.clean(value), value)
        }
    }

    func testOrthographicJoinersSurviveInOrdinaryDisplayText() {
        let names = ["می\u{200C}روم", "क्\u{200D}ष", "Artist 👩\u{200D}🎤"]
        for name in names {
            XCTAssertEqual(AudienceFeed.clean(name), name)
        }
        XCTAssertNil(AudienceFeed.clean("\u{200C}\u{200D}"))
    }

    func testControlAndFormatCharactersAreStrippedAndLengthIsBounded() {
        XCTAssertEqual(AudienceFeed.clean("  A\u{0}B\n\tC\u{202E}D\u{200B}E  "), "A B C D E")
        XCTAssertNil(AudienceFeed.clean("\u{7}\u{202E}  "))
        XCTAssertEqual(AudienceFeed.clean("AC/DC"), "AC/DC")
        let long = AudienceFeed.clean(String(repeating: "x", count: 500))
        XCTAssertEqual(long?.count, AudienceFeed.maxLength)
    }
}
