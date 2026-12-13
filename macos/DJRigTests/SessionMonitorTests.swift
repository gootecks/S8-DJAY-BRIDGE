@testable import DJRig
import S8Views
import XCTest

final class SessionMonitorTests: XCTestCase {
    private struct Deck {
        var generation: UInt64 = 1
        var age = 50.0
        var position: Double? = 10
        var playing: Bool? = true
        var loaded = true
    }

    private func readout(
        source: String? = "producer-a", state: HubFrame.SourceState = .receiving, decks: [Int: Deck]
    ) -> RigReadout {
        var snapshots: [Int: DeckSnapshot] = [:]
        var readings: [Int: RigDeckReading] = [:]
        for (number, deck) in decks {
            snapshots[number] = DeckSnapshot(
                deck: number, title: deck.loaded ? "Track" : nil, elapsed: deck.position,
                playing: deck.playing ?? false, playbackInferred: deck.playing == nil
            )
            readings[number] = RigDeckReading(
                loadGeneration: deck.generation, observationAgeMilliseconds: deck.age,
                hasLoadedTrack: deck.loaded, observedPlaying: deck.playing
            )
        }
        return RigReadout(
            health: "Live", decks: snapshots,
            source: source.map { RigSourceReading(sessionId: $0, state: state, observationAgeMilliseconds: 40) },
            deckReadings: readings
        )
    }

    private func kinds(_ monitor: SessionMonitor, deck: Int? = nil) -> [SessionMonitor.Kind] {
        monitor.events.filter { deck == nil || $0.deck == deck }.map(\.kind)
    }

    func testHiddenAndMissingDecksAreTrackedIndependently() {
        var monitor = SessionMonitor()
        monitor.observe(readout(decks: [1: Deck(), 4: Deck(position: 5, playing: false)]), at: 0)
        XCTAssertEqual(monitor.stats[1]?.availability, .fresh)
        XCTAssertEqual(monitor.stats[2]?.availability, .missing)
        XCTAssertEqual(monitor.stats[3]?.availability, .missing)
        XCTAssertEqual(monitor.stats[4]?.availability, .fresh)
        XCTAssertEqual(monitor.stats[1]?.evidence, .confirmedPlaying)
        XCTAssertEqual(monitor.stats[4]?.evidence, .confirmedPaused)

        monitor.observe(readout(decks: [1: Deck(position: 10.25), 4: Deck(position: 5, playing: false)]), at: 0.25)
        XCTAssertEqual(monitor.stats[1]?.motion, .moving)
        XCTAssertEqual(monitor.stats[4]?.motion, .still)
        XCTAssertEqual(monitor.stats[2]?.observations, 0)
        XCTAssertTrue(monitor.events.isEmpty)
    }

    func testInferredPlayIsNotConfirmed() {
        var monitor = SessionMonitor()
        monitor.observe(readout(decks: [2: Deck(playing: nil)]), at: 0)
        XCTAssertEqual(monitor.stats[2]?.evidence, .inferredPaused)
        XCTAssertEqual(monitor.stats[2]?.evidence.isConfirmed, false)
    }

    func testSamplingGapIsSeparateFromSourceAge() {
        var monitor = SessionMonitor()
        monitor.observe(readout(decks: [1: Deck(age: 900, position: 10)]), at: 0)
        monitor.observe(readout(decks: [1: Deck(age: 900, position: 10.25)]), at: 0.25)
        XCTAssertEqual(monitor.sampling.gaps, 0)
        XCTAssertEqual(monitor.stats[1]?.longestAgeMilliseconds, 900)

        // The app did not poll for 3 s while the source stayed fresh and the track kept playing.
        monitor.observe(readout(decks: [1: Deck(age: 30, position: 13.25)]), at: 3.25)
        XCTAssertEqual(monitor.sampling.gaps, 1)
        XCTAssertEqual(monitor.sampling.longestInterval, 3.0, accuracy: 1e-9)
        XCTAssertEqual(kinds(monitor), [.samplingGap(seconds: 3.0)])
        XCTAssertEqual(monitor.stats[1]?.seeks, 0)
        XCTAssertEqual(monitor.stats[1]?.motion, .moving)
        XCTAssertEqual(monitor.stats[1]?.ageMilliseconds, 30)
    }

    func testSeekIsNotMotionAndPauseIsNotSeek() {
        var monitor = SessionMonitor()
        monitor.observe(readout(decks: [1: Deck(position: 10)]), at: 0)
        monitor.observe(readout(decks: [1: Deck(position: 60)]), at: 0.25)
        XCTAssertEqual(monitor.stats[1]?.seeks, 1)
        XCTAssertEqual(monitor.stats[1]?.lastSeekDelta ?? 0, 50, accuracy: 1e-9)

        monitor.observe(readout(decks: [1: Deck(position: 20)]), at: 0.5)
        XCTAssertEqual(monitor.stats[1]?.seeks, 2)

        monitor.observe(readout(decks: [1: Deck(position: 20.1, playing: false)]), at: 0.75)
        XCTAssertEqual(monitor.stats[1]?.seeks, 2)
        XCTAssertEqual(monitor.stats[1]?.pauses, 1)
        XCTAssertEqual(kinds(monitor, deck: 1), [.seek(delta: 50), .seek(delta: -40), .paused])

        monitor.observe(readout(decks: [1: Deck(position: 20.1, playing: false)]), at: 5)
        XCTAssertEqual(monitor.stats[1]?.motion, .still)
        XCTAssertEqual(monitor.stats[1]?.seeks, 2, "A paused deck that stays put is continuous.")

        monitor.observe(readout(decks: [1: Deck(position: 20.3, playing: true)]), at: 5.25)
        XCTAssertEqual(kinds(monitor, deck: 1).last, .resumed)
    }

    func testLoadAndSourceReplacementRestartHistoryWithoutSeek() {
        var monitor = SessionMonitor()
        monitor.observe(readout(decks: [1: Deck(position: 200)]), at: 0)
        monitor.observe(readout(decks: [1: Deck(generation: 2, position: 0)]), at: 0.25)
        XCTAssertEqual(monitor.stats[1]?.loadChanges, 1)
        XCTAssertEqual(monitor.stats[1]?.seeks, 0)
        XCTAssertEqual(monitor.stats[1]?.motion, .unknown)

        monitor.observe(readout(source: "producer-b", decks: [1: Deck(generation: 2, position: 90)]), at: 0.5)
        XCTAssertEqual(monitor.stats[1]?.sourceChanges, 1)
        XCTAssertEqual(monitor.stats[1]?.seeks, 0)
        XCTAssertEqual(kinds(monitor, deck: 1), [.loadChanged, .sourceChanged])
        XCTAssertEqual(monitor.sourceIdentifier, "producer-b")

        monitor.observe(readout(source: "producer-b", decks: [1: Deck(generation: 2, position: 90.25)]), at: 0.75)
        XCTAssertEqual(monitor.stats[1]?.motion, .moving)
    }

    func testStaleDeckDropsBaselineAndRecoversWithoutClaimingASeek() {
        var monitor = SessionMonitor()
        monitor.observe(readout(decks: [1: Deck(), 2: Deck()]), at: 0)
        monitor.observe(readout(decks: [1: Deck(age: 1000, position: 10.25), 2: Deck(position: 10.25)]), at: 0.25)
        XCTAssertEqual(monitor.stats[1]?.availability, .stale)
        XCTAssertEqual(monitor.stats[1]?.evidence, .unknown)
        XCTAssertNil(monitor.stats[1]?.position)
        XCTAssertEqual(monitor.stats[2]?.availability, .fresh, "Decks go stale independently.")
        XCTAssertEqual(monitor.stats[1]?.staleTransitions, 1)

        monitor.observe(readout(decks: [1: Deck(position: 300), 2: Deck(position: 10.5)]), at: 4)
        XCTAssertEqual(monitor.stats[1]?.availability, .fresh)
        XCTAssertEqual(monitor.stats[1]?.seeks, 0)
        XCTAssertEqual(monitor.stats[1]?.loadChanges, 0)
        XCTAssertEqual(kinds(monitor, deck: 1), [.stale, .recovered])
    }

    func testStaleSourceMakesEveryDeckStale() {
        var monitor = SessionMonitor()
        monitor.observe(readout(decks: [1: Deck(), 3: Deck()]), at: 0)
        monitor.observe(readout(state: .stale, decks: [1: Deck(), 3: Deck()]), at: 0.25)
        XCTAssertEqual(monitor.stats[1]?.availability, .stale)
        XCTAssertEqual(monitor.stats[3]?.availability, .stale)
        XCTAssertEqual(monitor.sourceState, .stale)
    }

    func testUnloadedAndRemovedDecksReportUnavailable() {
        var monitor = SessionMonitor()
        monitor.observe(readout(decks: [1: Deck(), 2: Deck()]), at: 0)
        monitor.observe(readout(decks: [1: Deck(loaded: false), 2: Deck()]), at: 0.25)
        XCTAssertEqual(monitor.stats[1]?.availability, .noTrack)
        XCTAssertEqual(kinds(monitor, deck: 1), [.unavailable])
        monitor.observe(readout(decks: [1: Deck(loaded: false)]), at: 0.5)
        XCTAssertEqual(monitor.stats[2]?.availability, .missing)
        XCTAssertEqual(kinds(monitor, deck: 2), [.unavailable])
    }

    func testConfirmedPlayWithoutMotionIsReportedOnce() {
        var monitor = SessionMonitor()
        for step in 0 ... 20 {
            monitor.observe(readout(decks: [1: Deck(position: 10)]), at: Double(step) * 0.25)
        }
        XCTAssertEqual(kinds(monitor, deck: 1), [.stalledPlayback])
    }

    func testResumeAfterLongSamplingGapDoesNotReportAnImmediateStall() {
        var monitor = SessionMonitor()
        monitor.observe(readout(decks: [1: Deck(position: 10)]), at: 0)
        monitor.observe(readout(decks: [1: Deck(position: 10.5)]), at: 0.5)
        for time in [60.0, 61, 62] {
            monitor.observe(readout(decks: [1: Deck(position: 10.5)]), at: time)
        }
        XCTAssertEqual(kinds(monitor, deck: 1), [], "Unobserved stillness is not a stall.")
        XCTAssertEqual(monitor.sampling.gaps, 1)
        monitor.observe(readout(decks: [1: Deck(position: 10.5)]), at: 63)
        XCTAssertEqual(kinds(monitor, deck: 1), [.stalledPlayback], "Stalls are measured from the resume.")
    }

    func testStallIsNotRepeatedAfterPauseAndResumeUntilItPersistsAgain() {
        var monitor = SessionMonitor()
        func sample(_ time: Double, playing: Bool) {
            monitor.observe(readout(decks: [1: Deck(position: 10, playing: playing)]), at: time)
        }
        for time in 0 ... 3 {
            sample(Double(time), playing: true)
        }
        sample(4, playing: false)
        sample(5, playing: false)
        sample(6, playing: true)
        XCTAssertEqual(kinds(monitor, deck: 1), [.stalledPlayback, .paused, .resumed])
        sample(7, playing: true)
        sample(8, playing: true)
        XCTAssertEqual(kinds(monitor, deck: 1).filter { $0 == .stalledPlayback }.count, 1)
        sample(9, playing: true)
        sample(10, playing: true)
        XCTAssertEqual(kinds(monitor, deck: 1).filter { $0 == .stalledPlayback }.count, 2)
    }

    func testEventsAreBoundedAndResetClearsEverything() {
        var monitor = SessionMonitor()
        for step in 0 ..< (SessionMonitor.eventCapacity * 2) {
            monitor.observe(readout(decks: [1: Deck(generation: UInt64(step))]), at: Double(step) * 0.25)
        }
        XCTAssertEqual(monitor.events.count, SessionMonitor.eventCapacity)
        XCTAssertEqual(monitor.events.last?.kind, .loadChanged)
        XCTAssertGreaterThan(monitor.events.first?.sequence ?? 0, 1, "Oldest events are dropped first.")

        monitor.reset()
        XCTAssertEqual(monitor, SessionMonitor())
        monitor.observe(readout(decks: [1: Deck(generation: 9, position: 500)]), at: 100)
        XCTAssertTrue(monitor.events.isEmpty, "A reset starts a new baseline; it is not a load change.")
        XCTAssertEqual(monitor.sampling.gaps, 0)
    }
}
