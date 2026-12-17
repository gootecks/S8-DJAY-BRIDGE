@testable import DJRig
import S8Views
import XCTest

final class RigSessionTests: XCTestCase {
    @MainActor
    func testOneSubscriptionAndHardwareCapabilitiesIndependentOfTelemetry() {
        let feed = FakeRigFeed()
        let session = RigSession(feed: feed)
        let selection = RigSelection()

        _ = session.sample(running: true, selection: selection)
        XCTAssertEqual(feed.samples, 0)
        XCTAssertNil(session.selectedPanelPair)

        session.start()
        session.start()
        XCTAssertEqual(feed.starts, 1)
        XCTAssertNil(session.sample(running: true, selection: selection).source)
        XCTAssertTrue(session.allowsPanels)
        XCTAssertTrue(session.allowsManualMIDIAndFeedback)
        XCTAssertEqual(session.selectedPanelPair?.left.deck, 1)
        XCTAssertNil(session.selectedPanelPair?.left.title)

        _ = session.sample(running: true, selection: selection, feedbackAvailable: false)
        XCTAssertTrue(session.allowsPanels)
        XCTAssertTrue(session.allowsManualMIDI)
        XCTAssertFalse(session.allowsNativeFeedback)
        XCTAssertFalse(session.allowsManualMIDIAndFeedback)

        _ = session.sample(running: false, selection: selection, panelsReady: true)
        XCTAssertTrue(session.allowsPanels)
        XCTAssertFalse(session.allowsManualMIDI)
        XCTAssertFalse(session.allowsNativeFeedback)
        XCTAssertFalse(session.allowsManualMIDIAndFeedback)
        _ = session.sample(running: false, selection: selection)
        XCTAssertFalse(session.allowsPanels)
        XCTAssertFalse(session.allowsManualMIDI)
        XCTAssertFalse(session.allowsNativeFeedback)
        XCTAssertNil(session.selectedPanelPair)
        XCTAssertEqual(feed.starts, 1)
        XCTAssertEqual(feed.samples, 4)

        session.stop()
        session.stop()
        XCTAssertEqual(feed.stops, 1)
    }

    @MainActor
    func testIdentityChangesWithDeckLoadAndSourceWithoutRetainingOldMusic() {
        let feed = FakeRigFeed()
        let session = RigSession(feed: feed)
        session.start()
        feed.readout = RigReadout(
            health: "Live",
            decks: [1: DeckSnapshot(deck: 1, title: "First", playing: true),
                    2: DeckSnapshot(deck: 2, title: "First", playing: true)],
            source: Self.source("producer-a"),
            deckReadings: [1: Self.reading(1), 2: Self.reading(1)]
        )
        let initial = session.sample(running: false, selection: RigSelection())
        XCTAssertTrue(initial.hasLiveDeckData)
        XCTAssertEqual(initial.decks[1]?.title, "First")
        XCTAssertEqual(initial.deckReadings[1]?.observedPlaying, true)
        XCTAssertEqual(session.state.decks[1]?.track?.identity, .init(source: "producer-a", deck: 1, generation: 1))
        XCTAssertEqual(session.state.decks[2]?.track?.identity, .init(source: "producer-a", deck: 2, generation: 1))

        feed.readout = RigReadout(
            health: "Live",
            decks: [1: DeckSnapshot(deck: 1, notice: "Track metadata unavailable")],
            source: Self.source("producer-a"),
            deckReadings: [1: Self.reading(2, playing: false)]
        )
        let replaced = session.sample(running: false, selection: RigSelection())
        XCTAssertTrue(replaced.hasLiveDeckData, "A confirmed paused deck is still live.")
        XCTAssertNil(replaced.decks[1]?.title)
        XCTAssertEqual(replaced.deckReadings[1]?.observedPlaying, false)
        XCTAssertEqual(session.state.decks[1]?.track?.identity, .init(source: "producer-a", deck: 1, generation: 2))
        XCTAssertNil(session.state.decks[2]?.track)

        feed.readout = RigReadout(
            health: "Live", decks: [1: DeckSnapshot(deck: 1, title: "Other producer", playing: true)],
            source: Self.source("producer-b"), deckReadings: [1: Self.reading(2)]
        )
        let otherSource = session.sample(running: false, selection: RigSelection())
        XCTAssertEqual(otherSource.decks[1]?.title, "Other producer")
        XCTAssertEqual(session.state.decks[1]?.track?.identity, .init(source: "producer-b", deck: 1, generation: 2))
    }

    @MainActor
    func testBothSelectedPanelsFollowEstimatedPlayPauseAndTrackReplacement() throws {
        let feed = FakeRigFeed()
        let session = RigSession(feed: feed)
        session.start()
        let selection = RigSelection(left: 3, right: 4)
        let phases: [PanelPhase] = [
            .init(generation: 1, position: 0, leftPlaying: false, rightPlaying: false, estimated: false),
            .init(generation: 1, position: 1, leftPlaying: true, rightPlaying: false, estimated: true),
            .init(generation: 1, position: 2, leftPlaying: false, rightPlaying: true, estimated: true),
            .init(generation: 1, position: 3, leftPlaying: false, rightPlaying: false, estimated: true),
            .init(generation: 2, position: 0, leftPlaying: false, rightPlaying: false, estimated: true)
        ]
        for phase in phases {
            let left = DeckSnapshot(
                deck: 3, title: "Left \(phase.generation)", artist: "Left artist",
                elapsed: phase.position, duration: 300, playing: phase.leftPlaying, playbackInferred: phase.estimated
            )
            let right = DeckSnapshot(
                deck: 4, title: "Right \(phase.generation)", artist: "Right artist",
                elapsed: phase.position + 10, duration: 240, playing: phase.rightPlaying,
                playbackInferred: phase.estimated
            )
            let leftObserved = phase.estimated ? nil : phase.leftPlaying
            let rightObserved = phase.estimated ? nil : phase.rightPlaying
            feed.readout = RigReadout(
                health: "Live", decks: [3: left, 4: right], source: Self.source("producer-a"),
                deckReadings: [3: Self.reading(phase.generation, playing: leftObserved, transport: phase.leftPlaying),
                               4: Self.reading(phase.generation, playing: rightObserved, transport: phase.rightPlaying)]
            )

            let readout = session.sample(running: true, selection: selection)
            XCTAssertTrue(readout.hasLiveDeckData)
            XCTAssertEqual(readout.decks[3], left)
            XCTAssertEqual(readout.decks[4], right)
            XCTAssertEqual(session.selectedPanelPair?.left, left)
            XCTAssertEqual(session.selectedPanelPair?.right, right)
            XCTAssertEqual([3, 4].map { readout.deckReadings[$0]?.observedPlaying }, [leftObserved, rightObserved])
            // Protected loads witness peers by this value (#301); dropping it refuses every load.
            let transport = [3, 4].map { readout.deckReadings[$0]?.transportPlaying }
            XCTAssertEqual(transport, [phase.leftPlaying, phase.rightPlaying])
            XCTAssertEqual(Set([3, 4].map { session.state.decks[$0]?.track?.identity.generation }), [phase.generation])
        }

        let stale = try XCTUnwrap(feed.readout.decks[3])
        let unloaded = DeckSnapshot(deck: 4, notice: "No track loaded")
        feed.readout = RigReadout(
            health: "Live", decks: [3: stale, 4: unloaded], source: Self.source("producer-a"),
            deckReadings: [3: Self.reading(2, age: RigFeedState.maxObservationAge, playing: nil),
                           4: Self.reading(2, hasLoadedTrack: false, playing: nil)]
        )
        let notLive = session.sample(running: true, selection: selection)
        XCTAssertFalse(notLive.hasLiveDeckData)
        XCTAssertEqual(session.selectedPanelPair?.left, DeckSnapshot(deck: 3, notice: "Deck telemetry stale"))
        XCTAssertEqual(session.selectedPanelPair?.right, unloaded)
    }

    @MainActor
    func testSelectionAndAgesDoNotInventPlaybackOrChangeUnchangedPanelContent() {
        let feed = FakeRigFeed()
        let session = RigSession(feed: feed)
        session.start()
        // An old source baseline does not expire a different, freshly observed deck.
        let source = Self.source("producer-a", age: RigFeedState.maxObservationAge)
        let observed = DeckSnapshot(deck: 1, title: "Observed", playing: true)
        let unconfirmed = DeckSnapshot(deck: 3, title: "Not evidence", playing: true, notice: "Playback unconfirmed")
        feed.readout = RigReadout(
            health: "Live", decks: [1: observed, 3: unconfirmed], source: source,
            deckReadings: [1: Self.reading(1), 3: Self.reading(1, hasLoadedTrack: false, playing: nil)]
        )
        let readout = session.sample(running: true, selection: RigSelection())
        XCTAssertEqual(readout.source, source)
        XCTAssertEqual(readout.decks[1], observed)
        let firstPair = session.selectedPanelPair

        feed.readout = RigReadout(
            health: "Live", decks: [1: observed, 3: unconfirmed], source: source,
            deckReadings: [1: Self.reading(1, age: 150), 3: Self.reading(1, hasLoadedTrack: false, playing: nil)]
        )
        let aged = session.sample(running: true, selection: RigSelection())
        XCTAssertEqual(aged.deckReadings[1]?.observationAgeMilliseconds, 150)
        XCTAssertEqual(session.selectedPanelPair, firstPair)

        let selected = session.sample(running: true, selection: RigSelection(left: 3))
        XCTAssertEqual(session.selectedPanelPair?.left, DeckSnapshot(deck: 3, notice: "Playback unconfirmed"))
        XCTAssertNil(session.state.decks[3]?.track)
        XCTAssertNil(selected.deckReadings[3]?.observedPlaying)
        XCTAssertEqual(selected.decks[1], observed)
    }

    @MainActor
    func testLossAndSessionRestartDoNotRestoreStaleTelemetry() {
        let feed = FakeRigFeed()
        let session = RigSession(feed: feed)
        let selection = RigSelection()
        let source = Self.source("producer-a")
        let observed = DeckSnapshot(deck: 1, title: "Before loss", playing: true)
        feed.readout = RigReadout(
            health: "Live", decks: [1: observed], source: source, deckReadings: [1: Self.reading(1)]
        )
        session.start()
        XCTAssertEqual(session.sample(running: true, selection: selection).decks[1], observed)

        feed.readout = RigReadout(
            health: "No telemetry", decks: [1: observed], source: source,
            deckReadings: [1: Self.reading(1, age: RigFeedState.maxObservationAge)]
        )
        let expired = session.sample(running: true, selection: selection)
        XCTAssertEqual(expired.decks[1], DeckSnapshot(deck: 1, notice: "Deck telemetry stale"))
        XCTAssertNil(expired.deckReadings[1]?.observedPlaying)
        XCTAssertNil(session.selectedPanelPair?.left.title)
        XCTAssertTrue(session.allowsManualMIDIAndFeedback)

        session.stop()
        let stopped = session.sample(running: true, selection: selection)
        XCTAssertTrue(stopped.decks.isEmpty)
        XCTAssertTrue(stopped.deckReadings.isEmpty)
        XCTAssertNil(stopped.source)
        XCTAssertNil(session.selectedPanelPair)

        session.start()
        XCTAssertEqual(feed.starts, 2)
        XCTAssertEqual(session.sample(running: true, selection: selection), expired)

        // Losing the source revokes all track data, even if a former deck still has a fresh-looking age.
        feed.readout = RigReadout(health: "Offline", decks: [1: observed], deckReadings: [1: Self.reading(1)])
        let disconnected = session.sample(running: true, selection: selection)
        XCTAssertNil(disconnected.source)
        XCTAssertNil(disconnected.deckReadings[1]?.observedPlaying)
        XCTAssertNil(session.selectedPanelPair?.left.title)
    }
}

extension RigSessionTests {
    @MainActor
    func testMetadataGuidanceSurvivesSessionAndNeverClaimsStaleOrStoppedDecks() {
        let feed = FakeRigFeed()
        let session = RigSession(feed: feed)
        session.start()
        let untitled = DeckSnapshot(deck: 1, elapsed: 12, playing: true, notice: "Track metadata unavailable")
        feed.readout = RigReadout(
            health: "Live",
            decks: [1: untitled, 2: DeckSnapshot(deck: 2, title: "Known", playing: true)],
            source: Self.source("producer-a"),
            deckReadings: [1: Self.reading(1), 2: Self.reading(1)]
        )
        let live = session.sample(running: false, selection: RigSelection())
        XCTAssertEqual(live.decks[1]?.notice, "Track metadata unavailable")
        XCTAssertEqual(live.decks[1]?.elapsed, 12)
        let advice = live.metadataGuidance(for: 1)
        XCTAssertTrue(advice?.contains("Deck A") == true)
        XCTAssertTrue(live.needsTitleRecovery)
        XCTAssertEqual(live.recoveryStatus(for: 2), "Known")
        XCTAssertNil(live.metadataGuidance(for: 2))
        XCTAssertNil(live.metadataGuidance(for: 3))

        feed.readout = RigReadout(
            health: "Live", decks: [1: untitled], source: Self.source("producer-a"),
            deckReadings: [1: Self.reading(1, age: RigFeedState.maxObservationAge)]
        )
        XCTAssertNil(session.sample(running: false, selection: RigSelection()).metadataGuidance(for: 1))

        feed.readout = RigReadout(
            health: "No telemetry", decks: [1: untitled], source: Self.source("producer-a"),
            deckReadings: [1: Self.reading(1)]
        )
        XCTAssertNil(session.sample(running: false, selection: RigSelection()).metadataGuidance(for: 1))
    }

    @MainActor
    func testUnknownLoadSurvivesSessionRoundTripAsTypedState() {
        let feed = FakeRigFeed()
        let session = RigSession(feed: feed)
        session.start()
        var unknown = Self.reading(1, hasLoadedTrack: false, playing: nil)
        unknown.loadUnknown = true
        feed.readout = RigReadout(
            health: "Live", decks: [1: DeckSnapshot(deck: 1, notice: "Loading")], source: Self.source("producer-a"),
            deckReadings: [1: unknown, 2: Self.reading(1, hasLoadedTrack: false, playing: nil)]
        )
        let readout = session.sample(running: false, selection: RigSelection())
        XCTAssertEqual(readout.deckReadings[1], unknown)
        XCTAssertEqual(readout.deckReadings[1]?.loadUnknown, true)
        XCTAssertEqual(readout.deckReadings[2]?.loadUnknown, false)
        XCTAssertEqual(session.state.decks[1]?.reading?.loadUnknown, true)

        feed.readout = RigReadout(
            health: "Live", decks: [:], source: Self.source("producer-a"), deckReadings: [3: unknown]
        )
        XCTAssertEqual(session.sample(running: false, selection: RigSelection()).deckReadings[3]?.loadUnknown, true)
    }

    @MainActor
    func testOwnedReceiverExitClearsTitlesWithoutRevokingManualControlsAndAcceptsOnlyCurrentDecks() throws {
        let feed = FakeRigFeed()
        let session = RigSession(feed: feed)
        let selection = RigSelection(left: 3, right: 4)
        session.start()
        feed.readout = RigReadout(
            health: "Live", decks: [3: DeckSnapshot(deck: 3, title: "Old", playing: true)],
            source: Self.source("exited"), deckReadings: [3: Self.reading(9)]
        )
        XCTAssertEqual(session.sample(running: true, selection: selection).decks[3]?.title, "Old")

        feed.resetOnStop = true
        session.replaceReceiver()
        let disconnected = session.sample(running: true, selection: selection)
        XCTAssertNil(disconnected.decks[3]?.title)
        XCTAssertNil(disconnected.deckReadings[3]?.observedPlaying)
        XCTAssertTrue(session.allowsManualMIDIAndFeedback)

        var incoming = RigFeedState(phase: .open, requestedAt: 6000, openedAt: 6000)
        func deliver(_ fixture: [String: Any], at now: Double) throws {
            let bytes = try JSONSerialization.data(withJSONObject: fixture)
            let frame = try HubFrame.makeDecoder().decode(HubFrame.self, from: bytes)
            incoming.receive(frame, at: now)
        }
        try deliver(rigSource(1, at: 6001, session: otherRigSession), at: 6001)
        try deliver(rigDeck(2, at: 6002, deck: 3), at: 6002)
        try deliver(rigDeck(2, at: 5999, deck: 4, with: ["session_id": otherRigSession]), at: 6002)
        try deliver(rigDeck(3, at: 6003, deck: 3, with: [
            "session_id": otherRigSession, "title": "New C", "state": "paused", "playing": false
        ]), at: 6003)
        feed.readout = incoming.snapshot(at: 6003)
        let partial = session.sample(running: true, selection: selection)
        XCTAssertEqual(partial.decks[3]?.title, "New C")
        XCTAssertNil(partial.decks[4]?.title)

        try deliver(rigDeck(4, at: 7004, deck: 4, with: [
            "session_id": otherRigSession, "title": "New D", "state": "paused", "playing": false
        ]), at: 7004)
        feed.readout = incoming.snapshot(at: 7004)
        let later = session.sample(running: true, selection: selection)
        XCTAssertNil(later.decks[3]?.title, "A late fresh D cannot renew stale C")
        XCTAssertEqual(later.decks[4]?.title, "New D")
        XCTAssertTrue(session.allowsManualMIDIAndFeedback)
    }

    static func source(_ identifier: String, age: Double = 20) -> RigSourceReading {
        RigSourceReading(sessionId: identifier, state: .receiving, observationAgeMilliseconds: age)
    }

    static func reading(
        _ generation: UInt64, age: Double = 50, hasLoadedTrack: Bool = true, playing: Bool? = true,
        transport: Bool? = nil
    ) -> RigDeckReading {
        RigDeckReading(
            loadGeneration: generation, observationAgeMilliseconds: age,
            hasLoadedTrack: hasLoadedTrack, observedPlaying: playing, transportPlaying: transport
        )
    }

    private struct PanelPhase {
        let generation: UInt64
        let position: Double
        let leftPlaying: Bool
        let rightPlaying: Bool
        let estimated: Bool
    }
}

@MainActor
final class FakeRigFeed: RigFeeding {
    var readout = RigReadout(health: "Offline", decks: [:])
    private(set) var starts = 0
    private(set) var stops = 0
    private(set) var samples = 0
    var resetOnStop = false

    func start() {
        starts += 1
    }

    func stop() {
        stops += 1
        if resetOnStop {
            readout = RigReadout(health: "Connecting", decks: [:])
        }
    }

    func snapshot() -> RigReadout {
        samples += 1
        return readout
    }
}
