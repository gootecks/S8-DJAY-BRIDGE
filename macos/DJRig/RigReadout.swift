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
        return "\(name): loaded, but \(missing) received. See Track Titles."
    }

    var needsTitleRecovery: Bool {
        (1 ... 4).contains { freshlyLoaded($0) && decks[$0]?.title == nil }
    }

    /// Private recovery guidance covers every slot, not just decks that have sent a frame.
    var needsSenderRefresh: Bool {
        isServiceConnected && (1 ... 4).contains(where: needsRecovery)
    }

    private func needsRecovery(_ deck: Int) -> Bool {
        guard let reading = freshReading(deck) else { return true }
        return reading.loadUnknown || (reading.hasLoadedTrack && decks[deck]?.title == nil)
    }

    /// Only a truly cold receiver can reach the explicitly confirmed restart without four fresh readings.
    var hasManualRefreshTrigger: Bool {
        guard needsSenderRefresh, source?.state != .stale else { return false }
        if deckReadings.isEmpty {
            return true
        }
        return (1 ... 4).allSatisfy { deck in
            freshReading(deck) != nil && decks[deck]?.notice != "Deck telemetry stale"
        }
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

    func deckDataGuidance(for selectedDecks: some Collection<Int>) -> String? {
        guard isServiceConnected, !selectedDecks.isEmpty else { return nil }
        guard health == "Live", source?.state == .receiving else {
            return "No live OSC. After the set, check djay’s Enable OSC setting and destination (127.0.0.1:10000)."
        }
        var unavailable = false
        var unknown = false
        var loaded = false
        for deck in selectedDecks {
            guard let reading = freshReading(deck), decks[deck]?.notice != "Deck telemetry stale" else {
                unavailable = true
                continue
            }
            unknown = unknown || reading.loadUnknown
            loaded = loaded || reading.hasLoadedTrack
        }
        switch (unavailable, unknown, loaded) {
        case (true, true, _):
            return "OSC is live, but deck data is missing or unverified. Wait for fresh deck data."
        case (true, false, _):
            return "Deck data is missing or stale. Wait for fresh deck data."
        case (false, true, _):
            return "OSC is live, but deck loads aren’t verified. Compare with djay without changing tracks."
        case (false, false, false):
            return "Load a track in djay to see it here."
        case (false, false, true):
            return nil
        }
    }

    var recoveryInstructions: String {
        guard isServiceConnected else { return "Waiting for the djaykit connection." }
        guard needsSenderRefresh else { return "All four decks have current data." }
        let unverified = (1 ... 4).filter(needsRecovery)
        let missing = "Unverified: " + unverified.map(Self.deckName).joined(separator: ", ") + ". "
        if playbackDetected {
            return missing + "Playback detected. Wait until the set ends."
        }
        let guidance = deckDataGuidance(for: unverified) ?? "Check the affected decks in djay without changing tracks."
        return missing + guidance
    }

    func recoveryStatus(for deck: Int) -> String {
        guard isServiceConnected else { return "Receiver not connected" }
        guard let evidence = deckReadings[deck] else { return "No deck frame received" }
        if source?.state == .stale {
            return "Deck telemetry stale"
        }
        guard evidence.observationAgeMilliseconds != nil else { return "No live deck observation" }
        guard let reading = freshReading(deck) else { return "Deck telemetry stale" }
        let snapshot = decks[deck]
        if reading.loadUnknown {
            return snapshot?.notice == "Deck telemetry stale" ? "Deck telemetry stale" : "Deck state unknown"
        }
        guard reading.hasLoadedTrack else { return "No track loaded" }
        guard let title = snapshot?.title else { return "Waiting for title" }
        return snapshot?.artist.map { "\(title) — \($0)" } ?? title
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
