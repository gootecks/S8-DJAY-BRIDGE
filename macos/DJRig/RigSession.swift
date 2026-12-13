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
    private var started = false
    private(set) var state = SessionState()

    convenience init() {
        self.init(feed: RigFeed())
    }

    init(feed: any RigFeeding) {
        self.feed = feed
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
        return RigDeckPair(left: state.panelDeck(left), right: state.panelDeck(right))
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
        state = SessionState()
    }

    func sample(running: Bool, selection: RigSelection, feedbackAvailable: Bool = true) -> RigReadout {
        guard started else { return state.readout }
        let readout = feed.snapshot()
        var capabilities: SessionCapabilities = []
        if running {
            capabilities = [.panels, .manualMIDI]
            if feedbackAvailable {
                capabilities.insert(.nativeFeedback)
            }
        }
        let source = readout.source.map(SessionState.Source.init)
        state = SessionState(
            health: readout.health,
            source: source,
            decks: Self.liveDecks(from: readout, source: source),
            interface: SessionState.Interface(capabilities: capabilities, selection: [selection.left, selection.right])
        )
        return state.readout
    }

    private static func liveDecks(from readout: RigReadout, source: SessionState.Source?) -> [Int: SessionState.Deck] {
        let maxAge = RigFeedState.maxObservationAge
        var live: [Int: SessionState.Deck] = [:]
        live.reserveCapacity(max(readout.decks.count, readout.deckReadings.count))
        for (deck, snapshot) in readout.decks {
            let reading = readout.deckReadings[deck]
            let input = SessionState.DeckInput(
                reading: reading.map(SessionState.DeckReading.init),
                observation: reading?.observedPlaying.map { playing in
                    SessionState.TrackObservation(
                        playing: playing, title: snapshot.title, artist: snapshot.artist,
                        elapsed: snapshot.elapsed, duration: snapshot.duration
                    )
                },
                notice: snapshot.notice
            )
            live[deck] = SessionState.Deck(deck, input: input, source: source, maxObservationAge: maxAge)
        }
        for (deck, reading) in readout.deckReadings where live[deck] == nil {
            let input = SessionState.DeckInput(
                reading: SessionState.DeckReading(reading), observation: nil, notice: nil
            )
            live[deck] = SessionState.Deck(deck, input: input, source: source, maxObservationAge: maxAge)
        }
        return live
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
        self.init(generation: reading.loadGeneration, ageMilliseconds: reading.observationAgeMilliseconds)
    }
}

private extension SessionState {
    var readout: RigReadout {
        var snapshots: [Int: DeckSnapshot] = [:]
        var readings: [Int: RigDeckReading] = [:]
        snapshots.reserveCapacity(decks.count)
        for (deck, live) in decks {
            snapshots[deck] = snapshot(deck, live: live)
            if let reading = live.reading {
                readings[deck] = RigDeckReading(
                    loadGeneration: reading.generation, observationAgeMilliseconds: reading.ageMilliseconds,
                    observedPlaying: live.track?.observation.playing
                )
            }
        }
        return RigReadout(health: health, decks: snapshots, source: source?.readout, deckReadings: readings)
    }

    func panelDeck(_ number: Int) -> DeckSnapshot {
        guard let live = decks[number] else { return DeckSnapshot(deck: number, notice: "No live deck data") }
        return snapshot(number, live: live)
    }

    private func snapshot(_ number: Int, live: Deck) -> DeckSnapshot {
        let notice = live.revoked ? "Deck telemetry stale" : live.notice
        guard let track = live.track else { return DeckSnapshot(deck: number, notice: notice) }
        let observation = track.observation
        return DeckSnapshot(
            deck: track.identity.deck, title: observation.title, artist: observation.artist,
            elapsed: observation.elapsed, duration: observation.duration, playing: observation.playing, notice: notice
        )
    }
}
