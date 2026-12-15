@testable import DJRig
import S8Views
import XCTest

extension RigSessionTests {
    func testCoachSnapshotValidatesOptionalFieldsAndNeverSerializesClash() throws {
        let json = """
        {"schema":1,"deck":1,"title":"Track","loop_active":false,"bass_clash":true,"coach":{
            "schema":"coach/1","bpm":126,"key":"8A","bar":0,"beat":5,"section":" Chorus ",
            "next":"  ","bar_in":3,"bars_to_next":0,"line_fader":1.1,"drums":2,
            "bass":0,"harmonic":-0.1,"vocals":"unknown","audible":false
        }}
        """
        var snapshot = try HubFrame.makeDecoder().decode(DeckSnapshot.self, from: Data(json.utf8))
        XCTAssertFalse(snapshot.bassClash)
        XCTAssertEqual(snapshot.loopActive, false)
        XCTAssertEqual(snapshot.coach, DeckCoach(
            bpm: 126, key: "8A", section: "Chorus", barIn: 3, barsToNext: 0, drums: 2, bass: 0, audible: false
        ))
        snapshot.bassClash = true
        let restored = try DeckSnapshot.decode(snapshot.encoded())
        snapshot.bassClash = false
        XCTAssertEqual(restored, snapshot)

        let future = json.replacingOccurrences(of: "coach/1", with: "coach/2")
        let base = try HubFrame.makeDecoder().decode(DeckSnapshot.self, from: Data(future.utf8))
        XCTAssertEqual(base.title, "Track")
        XCTAssertEqual(base.loopActive, false)
        XCTAssertNil(base.coach)

        let old = try DeckSnapshot.decode(Data(#"{"schema":1,"deck":2,"title":"Old"}"#.utf8))
        XCTAssertNil(old.coach)
        XCTAssertNil(old.loopActive)
    }

    @MainActor
    func testBassClashRequiresOverTwoObservedBeatsOnBothDecksInTheSameOverlap() {
        let rig = CoachRig()
        // A was already positive. B comes in later at a faster tempo; A's earlier bars do not count.
        for time in stride(from: 0, through: 1875, by: 125) {
            let readout = rig.sample(time, right: time < 625 ? .inaudible : .valid)
            XCTAssertEqual(readout.decks[1]?.bassClash, false, "A at \(time) ms")
            XCTAssertEqual(readout.decks[2]?.bassClash, false, "B at \(time) ms")
        }
        let clash = rig.sample(2000)
        XCTAssertEqual(clash.decks[1]?.bassClash, true)
        XCTAssertEqual(clash.decks[2]?.bassClash, true)
        XCTAssertEqual(clash.decks[4]?.bassClash, false)
        XCTAssertEqual(rig.session.selectedPanelPair?.left.bassClash, true)
        XCTAssertEqual(rig.session.selectedPanelPair?.right.bassClash, true)
    }

    @MainActor
    func testBassClashRestartsAfterRevocationOrDiscontinuity() {
        let interruptions: [CoachRig.Input] = [
            .inaudible, .unknownAudible, .noFader, .noBass, .inferred, .paused, .stale, .unknownLoad, .reload,
            .seek, .rewind, .skippedBeat
        ]
        for input in interruptions {
            let rig = CoachRig()
            for time in stride(from: 0, to: 1500, by: 125) {
                _ = rig.sample(time)
            }
            XCTAssertEqual(rig.sample(1500).decks[1]?.bassClash, true)

            let interrupted = rig.sample(1625, right: input)
            XCTAssertEqual(interrupted.decks[1]?.bassClash, false, "\(input)")
            XCTAssertEqual(interrupted.decks[2]?.bassClash, false, "\(input)")
            XCTAssertEqual(rig.sample(1750).decks[1]?.bassClash, false, "\(input)")
            XCTAssertEqual(rig.sample(1875).decks[2]?.bassClash, false, "\(input)")
        }
    }

    @MainActor
    func testBassClashDoesNotSurviveObservationGapsPairChangesOrCancellation() {
        let rig = CoachRig()
        for time in stride(from: 0, to: 1500, by: 125) {
            _ = rig.sample(time)
        }
        XCTAssertEqual(rig.sample(1500).decks[2]?.bassClash, true)
        // Polling the same observation cannot renew the proof.
        XCTAssertEqual(rig.sample(1625, observedAt: 1500).decks[2]?.bassClash, true)
        XCTAssertEqual(rig.sample(2000, observedAt: 1500).decks[2]?.bassClash, false)
        XCTAssertEqual(rig.sample(2125).decks[2]?.bassClash, false)
        for time in stride(from: 2250, to: 3500, by: 125) {
            _ = rig.sample(time)
        }
        XCTAssertEqual(rig.sample(3500).decks[2]?.bassClash, true)

        let switched = rig.sample(3625, pair: (1, 4))
        XCTAssertEqual(switched.decks[1]?.bassClash, false)
        XCTAssertEqual(switched.decks[2]?.bassClash, false)
        XCTAssertEqual(switched.decks[4]?.bassClash, false)
        for time in stride(from: 3750, to: 5000, by: 125) {
            _ = rig.sample(time, pair: (1, 4))
        }
        let replacement = rig.sample(5000, pair: (1, 4))
        XCTAssertEqual(replacement.decks[1]?.bassClash, true)
        XCTAssertEqual(replacement.decks[2]?.bassClash, false)
        XCTAssertEqual(replacement.decks[4]?.bassClash, true)

        XCTAssertEqual(rig.sample(5125, pair: (1, 4), running: false).decks[4]?.bassClash, false)
        XCTAssertEqual(rig.sample(5250, pair: (1, 4)).decks[4]?.bassClash, false)
        for time in stride(from: 5375, to: 6500, by: 125) {
            _ = rig.sample(time, pair: (1, 4))
        }
        XCTAssertEqual(rig.sample(6500, pair: (1, 4)).decks[4]?.bassClash, true)
        rig.session.stop()
        rig.session.start()
        XCTAssertEqual(rig.sample(6625, pair: (1, 4)).decks[4]?.bassClash, false)
    }
}

@MainActor
private final class CoachRig {
    enum Input {
        case valid, inaudible, unknownAudible, noFader, noBass, inferred, paused, stale, unknownLoad, reload
        case seek, rewind, skippedBeat
    }

    private final class Clock {
        var now = 0.0
    }

    private let clock: Clock
    private let feed: FakeRigFeed
    let session: RigSession

    init() {
        let clock = Clock()
        let feed = FakeRigFeed()
        self.clock = clock
        self.feed = feed
        session = RigSession(feed: feed, now: { clock.now })
        session.start()
    }

    func sample(
        _ time: Int, observedAt: Int? = nil, right: Input = .valid,
        pair: (Int, Int) = (1, 2), running: Bool = true
    ) -> RigReadout {
        let observation = observedAt ?? time
        clock.now = Double(time + 10000)
        var deckReadings: [Int: RigDeckReading] = [:]
        var decks: [Int: DeckSnapshot] = [:]
        for number in [1, 2, 4] {
            let input = number == 2 ? right : .valid
            let age = input == .stale ? RigFeedState.maxObservationAge : Double(time - observation)
            deckReadings[number] = RigSessionTests.reading(
                input == .reload ? 2 : 1, age: age, playing: input == .inferred ? nil : input != .paused
            )
            deckReadings[number]?.loadUnknown = input == .unknownLoad
            let step = observation / (number == 1 ? 500 : 375) + (input == .skippedBeat ? 2 : 0)
            let offset: Double = switch input {
            case .seek: 30
            case .rewind: -1
            default: 0
            }
            let position = Double(observation) / 1000 + offset
            decks[number] = DeckSnapshot(
                deck: number, title: "Deck \(number)", elapsed: position, playing: input != .paused,
                playbackInferred: input == .inferred, loopActive: false,
                coach: DeckCoach(
                    bpm: number == 1 ? 120 : 160, bar: step / 4 + 1, beat: step % 4 + 1,
                    lineFader: input == .noFader ? nil : 0.5, bass: input == .noBass ? 0 : 0.5,
                    audible: input == .unknownAudible ? nil : input != .inaudible
                )
            )
        }
        feed.readout = RigReadout(
            health: "Live", decks: decks, source: RigSessionTests.source("producer-a"), deckReadings: deckReadings
        )
        return session.sample(running: running, selection: RigSelection(), coachPair: pair)
    }
}
