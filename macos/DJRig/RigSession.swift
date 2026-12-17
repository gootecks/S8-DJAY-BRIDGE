import S8Views

@MainActor
protocol RigFeeding: AnyObject {
    func start()
    func stop()
    func snapshot() -> RigReadout
}

extension RigFeed: RigFeeding {}

@MainActor
final class RigSession {
    private let feed: any RigFeeding
    private let savedCues: RigSavedCues?
    private let now: () -> Double
    private var coachEvidence = RigCoachEvidence()
    private var started = false
    private(set) var state = SessionState()

    convenience init() {
        self.init(feed: RigFeed(), savedCues: RigSavedCues())
    }

    init(
        feed: any RigFeeding, savedCues: RigSavedCues? = nil, now: @escaping () -> Double = RigMonotonicClock.now
    ) {
        self.feed = feed
        self.savedCues = savedCues
        self.now = now
    }

    var allowsPanels: Bool {
        state.interface.capabilities.contains(.panels)
    }

    var allowsManualMIDI: Bool {
        state.interface.capabilities.contains(.manualMIDI)
    }

    var allowsNativeFeedback: Bool {
        state.interface.capabilities.contains(.nativeFeedback)
    }

    var allowsManualMIDIAndFeedback: Bool {
        allowsManualMIDI && allowsNativeFeedback
    }

    var selectedPanelPair: RigDeckPair? {
        guard allowsPanels, let left = state.interface.selection.first, let right = state.interface.selection.last
        else {
            return nil
        }
        return RigDeckPair(
            left: state.panelDeck(left, bassClash: coachEvidence.hasClash(on: left)),
            right: state.panelDeck(right, bassClash: coachEvidence.hasClash(on: right))
        )
    }

    func start() {
        guard !started else { return }
        started = true
        feed.start()
    }

    func stop() {
        guard started else { return }
        started = false
        feed.stop()
        savedCues?.reset()
        coachEvidence = RigCoachEvidence()
        state = SessionState()
    }

    func replaceReceiver() {
        guard started else { return }
        feed.stop()
        savedCues?.reset()
        coachEvidence = RigCoachEvidence()
        feed.start()
    }

    func sample(
        running: Bool, selection: RigSelection, feedbackAvailable: Bool = true, panelsReady: Bool = false,
        coachPair: (left: Int, right: Int) = (1, 2)
    ) -> RigReadout {
        guard started else { return state.readout(coachEvidence: coachEvidence) }
        let readout = feed.snapshot()
        savedCues?.observe(readout)
        var capabilities: SessionCapabilities = []
        if running {
            capabilities = [.panels, .manualMIDI]
            if feedbackAvailable {
                capabilities.insert(.nativeFeedback)
            }
        } else if panelsReady {
            capabilities = [.panels]
        }
        let source = readout.source.map(SessionState.Source.init)
        state = SessionState(
            health: readout.health,
            source: source,
            decks: liveDecks(from: readout, source: source),
            interface: SessionState.Interface(capabilities: capabilities, selection: [selection.left, selection.right])
        )
        coachEvidence.observe(state, pair: coachPair, running: running, now: now())
        return state.readout(
            coachEvidence: coachEvidence, lastKnownTitles: readout.lastKnownTitles, phraseLocks: readout.phraseLocks
        )
    }

    private func liveDecks(from readout: RigReadout, source: SessionState.Source?) -> [Int: SessionState.Deck] {
        let maxAge = RigFeedState.maxObservationAge
        var live: [Int: SessionState.Deck] = [:]
        live.reserveCapacity(max(readout.decks.count, readout.deckReadings.count))
        for (deck, snapshot) in readout.decks {
            let reading = readout.deckReadings[deck]
            var evidence: SessionState.TrackEvidence?
            if let reading, reading.hasLoadedTrack, !reading.loadUnknown {
                var display = snapshot
                if let savedCues {
                    display.cues = savedCues.points(for: deck, duration: snapshot.duration)
                }
                evidence = SessionState.TrackEvidence(
                    snapshot: display, observedPlaying: reading.observedPlaying, trackID: reading.trackID,
                    transportPlaying: reading.transportPlaying
                )
            }
            let input = SessionState.DeckInput(
                reading: reading.map(SessionState.DeckReading.init), evidence: evidence, notice: snapshot.notice
            )
            live[deck] = SessionState.Deck(deck, input: input, source: source, maxObservationAge: maxAge)
        }
        for (deck, reading) in readout.deckReadings where live[deck] == nil {
            let input = SessionState.DeckInput(
                reading: SessionState.DeckReading(reading), evidence: nil, notice: nil
            )
            live[deck] = SessionState.Deck(deck, input: input, source: source, maxObservationAge: maxAge)
        }
        return live
    }

    /// Read straight from the feed during AppKit drag tracking, when the normal panel poll may be suspended.
    func liveBrowseReadout() -> RigReadout? {
        started ? feed.snapshot() : nil
    }
}

private extension SessionState.Source {
    init(_ reading: RigSourceReading) {
        let status: SessionState.SourceStatus = switch reading.state {
        case .unknown: .unknown
        case .receiving: .receiving
        case .stale: .stale
        }
        self.init(identifier: reading.sessionId, status: status, ageMilliseconds: reading.observationAgeMilliseconds)
    }

    var readout: RigSourceReading {
        let state: HubFrame.SourceState = switch status {
        case .unknown: .unknown
        case .receiving: .receiving
        case .stale: .stale
        }
        return RigSourceReading(sessionId: identifier, state: state, observationAgeMilliseconds: ageMilliseconds)
    }
}

private extension SessionState.DeckReading {
    init(_ reading: RigDeckReading) {
        self.init(
            generation: reading.loadGeneration, ageMilliseconds: reading.observationAgeMilliseconds,
            loadUnknown: reading.loadUnknown, startupTransport: reading.startupTransport
        )
    }
}

private extension SessionState {
    func readout(
        coachEvidence: RigCoachEvidence, lastKnownTitles: [Int: String] = [:],
        phraseLocks: [RigPhraseLockReading] = []
    ) -> RigReadout {
        var snapshots: [Int: DeckSnapshot] = [:]
        var readings: [Int: RigDeckReading] = [:]
        snapshots.reserveCapacity(decks.count)
        for (deck, live) in decks {
            snapshots[deck] = snapshot(deck, live: live, bassClash: coachEvidence.hasClash(on: deck))
            if let reading = live.reading {
                readings[deck] = RigDeckReading(
                    loadGeneration: reading.generation, observationAgeMilliseconds: reading.ageMilliseconds,
                    hasLoadedTrack: live.track != nil, observedPlaying: live.track?.evidence.observedPlaying,
                    loadUnknown: reading.loadUnknown, trackID: live.track?.evidence.trackID,
                    startupTransport: reading.startupTransport,
                    transportPlaying: live.track?.evidence.transportPlaying
                )
            }
        }
        return RigReadout(
            health: health, decks: snapshots, source: source?.readout, deckReadings: readings,
            lastKnownTitles: lastKnownTitles, phraseLocks: phraseLocks
        )
    }

    func panelDeck(_ number: Int, bassClash: Bool) -> DeckSnapshot {
        guard let live = decks[number] else { return DeckSnapshot(deck: number, notice: "No live deck data") }
        return snapshot(number, live: live, bassClash: bassClash)
    }

    private func snapshot(_ number: Int, live: Deck, bassClash: Bool) -> DeckSnapshot {
        guard var snapshot = live.track?.evidence.snapshot else {
            return DeckSnapshot(deck: number, notice: live.revoked ? "Deck telemetry stale" : live.notice)
        }
        snapshot.bassClash = bassClash
        return snapshot
    }
}
