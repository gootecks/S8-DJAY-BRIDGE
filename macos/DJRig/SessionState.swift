import S8Views

struct SessionCapabilities: OptionSet {
    let rawValue: Int

    static let panels = Self(rawValue: 1 << 0)
    // The hardware runtime owns both manual MIDI and native feedback; telemetry owns neither.
    static let manualMIDI = Self(rawValue: 1 << 1)
    static let nativeFeedback = Self(rawValue: 1 << 2)
}

struct SessionState {
    enum SourceStatus { case unknown, receiving, stale }

    struct Source {
        let identifier: String
        let status: SourceStatus
        let ageMilliseconds: Double?
    }

    struct DeckReading {
        let generation: UInt64
        let ageMilliseconds: Double?
        /// The source has not yet said whether this deck holds a track.
        var loadUnknown = false
        var startupTransport: RigDeckReading.StartupTransport?
    }

    struct TrackIdentity: Equatable {
        let source: String
        let deck: Int
        let generation: UInt64
    }

    struct TrackEvidence {
        let snapshot: DeckSnapshot
        let observedPlaying: Bool?
        var trackID: String?
        var transportPlaying: Bool?
    }

    struct Track {
        let identity: TrackIdentity
        let evidence: TrackEvidence
    }

    struct Deck {
        let reading: DeckReading?
        let track: Track?
        let notice: String?
        let revoked: Bool

        init(_ deck: Int, input: DeckInput, source: Source?, maxObservationAge: Double) {
            reading = input.reading
            notice = input.notice
            track = Self.track(for: deck, input: input, source: source, maxObservationAge: maxObservationAge)
            revoked = track == nil && input.evidence != nil
        }

        private static func track(
            for deck: Int, input: DeckInput, source: Source?, maxObservationAge: Double
        ) -> Track? {
            // Fresh deck evidence, not a repeated source baseline, establishes this deck's state.
            guard let source, source.status == .receiving, let reading = input.reading,
                  let age = reading.ageMilliseconds, age >= 0, age < maxObservationAge,
                  let evidence = input.evidence
            else {
                return nil
            }
            return Track(
                identity: TrackIdentity(source: source.identifier, deck: deck, generation: reading.generation),
                evidence: evidence
            )
        }
    }

    struct DeckInput {
        let reading: DeckReading?
        let evidence: TrackEvidence?
        let notice: String?
    }

    struct Interface {
        let capabilities: SessionCapabilities
        let selection: [Int]
    }

    let health: String
    let source: Source?
    let decks: [Int: Deck]
    let interface: Interface

    init(
        health: String = "Offline", source: Source? = nil, decks: [Int: Deck] = [:],
        interface: Interface = Interface(capabilities: [], selection: [])
    ) {
        self.health = health
        self.source = source
        self.decks = decks
        self.interface = interface
    }
}
