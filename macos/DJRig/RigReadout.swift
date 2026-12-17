import S8Views

struct RigReadout: Equatable {
    struct ResolvedLoad: Equatable, Sendable {
        let session: String
        let generation: UInt64
        let track: String
    }

    let health: String
    let decks: [Int: DeckSnapshot]
    let source: RigSourceReading?
    let deckReadings: [Int: RigDeckReading]
    /// Display-only titles reported by djaykit. These do not establish load, identity, or transport.
    let lastKnownTitles: [Int: String]
    /// Coach display only; never included in a load request or proof.
    let phraseLocks: [RigPhraseLockReading]

    init(
        health: String,
        decks: [Int: DeckSnapshot],
        source: RigSourceReading? = nil,
        deckReadings: [Int: RigDeckReading] = [:],
        lastKnownTitles: [Int: String] = [:],
        phraseLocks: [RigPhraseLockReading] = []
    ) {
        self.health = health
        self.decks = decks
        self.source = source
        self.deckReadings = deckReadings
        self.lastKnownTitles = lastKnownTitles
        self.phraseLocks = phraseLocks
    }

    /// Why a deck that is freshly loaded has no title, and what to do about it. Nil when the deck is not
    /// freshly loaded (stale, unloaded and unknown decks have their own notices) or its title is present.
    func metadataGuidance(for deck: Int) -> String? {
        guard freshlyLoaded(deck), let snapshot = decks[deck], snapshot.title == nil else { return nil }
        let name = Self.deckName(deck)
        let missing = snapshot.artist == nil ? "no title or artist" : "no title"
        return "\(name): loaded, but \(missing) received. See Recover track titles above."
    }

    var needsTitleRecovery: Bool {
        (1 ... 4).contains { freshlyLoaded($0) && decks[$0]?.title == nil }
    }

    var needsSenderRefresh: Bool {
        isServiceConnected && (
            !hasLiveDeckData || needsTitleRecovery || deckReadings.values.contains { $0.loadUnknown }
        )
    }

    var playbackDetected: Bool {
        (1 ... 4).contains {
            decks[$0]?.playing == true || deckReadings[$0]?.observedPlaying == true
                || freshReading($0)?.startupTransport == .moving
        }
    }

    /// This evidence is private to sender recovery. It never fills a title, marks a deck as loaded,
    /// or supplies confirmed transport to the rest of the rig.
    var stoppedStartupEvidence: RigTitleRecovery.Evidence? {
        guard let session = source?.sessionId else { return nil }
        var stopped: [RigTitleRecovery.Deck] = []
        var missingTitle = false
        for deck in 1 ... 4 {
            guard let reading = freshReading(deck), let transport = reading.startupTransport else { return nil }
            switch transport {
            case .moving: return nil
            case .empty: break
            case let .stationary(_, hasTitle): missingTitle = missingTitle || !hasTitle
            }
            stopped.append(.init(generation: reading.loadGeneration, transport: transport))
        }
        return missingTitle ? RigTitleRecovery.Evidence(session: session, decks: stopped) : nil
    }

    var recoveryInstructions: String {
        guard isServiceConnected else { return "Waiting for the djaykit connection." }
        let unknown = (1 ... 4).filter {
            guard let reading = freshReading($0) else { return true }
            return reading.loadUnknown || (reading.hasLoadedTrack && decks[$0]?.title == nil)
        }
        let missing = unknown.isEmpty ? "" : "Unverified: " + unknown.map(Self.deckName).joined(separator: ", ") + ". "
        if playbackDetected {
            return missing + "Playback detected. Wait until the set ends. Restarting OSC interrupts all deck data."
        }
        if hasLiveDeckData, !needsTitleRecovery {
            return missing + "Compare the fresh titles below with djay. If data stays missing, check all four decks "
                + "after the set, stop the S8 and use Refresh titles."
        }
        return missing + "Check all four decks first. Outside a set, with playback stopped, open djay → Settings "
            + "→ Advanced → Enable OSC. Check 127.0.0.1:10000, then click Stop and Start under Status. "
            + "Wait for fresh titles below. "
            + "Don't reload a playing deck."
    }

    func recoveryStatus(for deck: Int) -> String {
        guard let reading = freshReading(deck), !reading.loadUnknown, let snapshot = decks[deck] else {
            return "Waiting for deck data"
        }
        guard reading.hasLoadedTrack else { return "No track loaded" }
        guard let title = snapshot.title else { return "Waiting for title" }
        return snapshot.artist.map { "\(title) — \($0)" } ?? title
    }

    private func freshlyLoaded(_ deck: Int) -> Bool {
        freshReading(deck)?.hasLoadedTrack == true
    }

    func freshReading(_ deck: Int) -> RigDeckReading? {
        guard health == "Live", source?.state == .receiving, let reading = deckReadings[deck],
              let age = reading.observationAgeMilliseconds, age >= 0, age < RigFeedState.maxObservationAge
        else { return nil }
        return reading
    }

    func resolvedLoad(for deck: Int) -> ResolvedLoad? {
        guard let session = source?.sessionId, let reading = freshLoadedReading(for: deck),
              let track = reading.trackID else { return nil }
        return ResolvedLoad(session: session, generation: reading.loadGeneration, track: track)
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
    enum StartupTransport: Equatable {
        case empty, moving
        case stationary(position: Double, hasTitle: Bool)
    }

    let loadGeneration: UInt64
    let observationAgeMilliseconds: Double?
    let hasLoadedTrack: Bool
    let observedPlaying: Bool?
    var loadUnknown = false
    var trackID: String?
    var startupTransport: StartupTransport?
    /// Observed or motion-inferred play state; see `HubFrame.Deck.transportPlaying`.
    var transportPlaying: Bool?
}

extension HubFrame.Deck {
    var startupTransport: RigDeckReading.StartupTransport? {
        guard state != .stale else { return nil }
        if playing == true {
            return .moving
        }
        if state == .unloaded {
            return .empty
        }
        guard loaded != false, playing == false, playingSource != nil, let time,
              time.isFinite, time >= 0 else { return nil }
        return .stationary(position: time, hasTitle: title?.allSatisfy(\.isWhitespace) == false)
    }
}
