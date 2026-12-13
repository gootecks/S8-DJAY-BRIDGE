import S8Views

struct RigReadout: Equatable {
    let health: String
    let decks: [Int: DeckSnapshot]
    let source: RigSourceReading?
    let deckReadings: [Int: RigDeckReading]

    init(
        health: String,
        decks: [Int: DeckSnapshot],
        source: RigSourceReading? = nil,
        deckReadings: [Int: RigDeckReading] = [:]
    ) {
        self.health = health
        self.decks = decks
        self.source = source
        self.deckReadings = deckReadings
    }

    /// Why a deck that is freshly loaded has no title, and what to do about it. Nil when the deck is not
    /// freshly loaded (stale, unloaded and unknown decks have their own notices) or its title is present.
    func metadataGuidance(for deck: Int) -> String? {
        guard freshlyLoaded(deck), let snapshot = decks[deck], snapshot.title == nil else { return nil }
        let name = Self.deckName(deck)
        let missing = snapshot.artist == nil ? "no title or artist" : "no title"
        let others = (1 ... 4).filter { $0 != deck && freshlyLoaded($0) && decks[$0]?.title != nil }
            .map(Self.deckName)
        let context = others.first.map { " \($0) has its title." } ?? ""
        return "\(name): loaded, but \(missing) received.\(context) Restart OSC in djay and wait; "
            + "don't reload a playing deck."
    }

    private func freshlyLoaded(_ deck: Int) -> Bool {
        guard health == "Live", source?.state == .receiving, let reading = deckReadings[deck],
              reading.hasLoadedTrack, let age = reading.observationAgeMilliseconds
        else { return false }
        return age >= 0 && age < RigFeedState.maxObservationAge
    }

    private static func deckName(_ deck: Int) -> String {
        switch deck {
        case 1: "Deck A"
        case 2: "Deck B"
        case 3: "Deck C"
        case 4: "Deck D"
        default: "Deck \(deck)"
        }
    }
}

struct RigSourceReading: Equatable {
    let sessionId: String
    let state: HubFrame.SourceState
    let observationAgeMilliseconds: Double?
}

struct RigDeckReading: Equatable {
    let loadGeneration: UInt64
    let observationAgeMilliseconds: Double?
    let hasLoadedTrack: Bool
    let observedPlaying: Bool?
    var loadUnknown = false
}
