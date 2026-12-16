import Foundation

/// Track untargeted decks by load generation and exact resolved ID, not display titles.
@MainActor
struct ProofPeers {
    struct Witness: Equatable {
        let generation: UInt64
        let track: String?
        let playing: Bool?
        let pausedPosition: Double?
    }

    let deck: Int
    let readout: RigProtectedLoad.Readout
    let session: String
    let generation: UInt64
    let baseline: [Int: Witness]

    /// An unknown baseline may have no observation timestamp at all. It is not an eject.
    static func unknownDecks(_ snapshot: RigReadout?) -> String {
        guard let snapshot, snapshot.source?.state != .stale else { return "" }
        return (1 ... 4).compactMap { deck -> String? in
            guard snapshot.deckReadings[deck]?.loadUnknown == true,
                  snapshot.decks[deck]?.notice != "Deck telemetry stale",
                  snapshot.freshReading(deck) != nil || snapshot.decks[deck]?.notice == "Deck state unknown"
            else { return nil }
            return deckLetter(deck)
        }.joined(separator: "/")
    }

    init(deck: Int, readout: @escaping RigProtectedLoad.Readout) throws {
        let initial = readout()
        guard Self.unknownDecks(initial).isEmpty else { throw RigProtectedLoad.Refusal.restartUnknown }
        guard let snapshot = initial, let session = snapshot.source?.sessionId,
              let target = snapshot.freshReading(deck), !target.loadUnknown
        else { throw RigProtectedLoad.Refusal.deckStale }
        if target.observedPlaying == true || snapshot.decks[deck]?.playing == true {
            throw RigProtectedLoad.Refusal.playing
        }
        guard !target.hasLoadedTrack else { throw RigProtectedLoad.Refusal.occupied }
        guard let peers = Self.witnesses(snapshot, excluding: deck) else { throw RigProtectedLoad.Refusal.deckStale }
        self.deck = deck
        self.readout = readout
        self.session = session
        generation = target.loadGeneration
        baseline = peers
    }

    static func witnesses(_ snapshot: RigReadout, excluding deck: Int) -> [Int: Witness]? {
        var result: [Int: Witness] = [:]
        for number in 1 ... 4 where number != deck {
            guard let reading = snapshot.freshReading(number), !reading.loadUnknown else { return nil }
            if reading.hasLoadedTrack {
                guard let track = snapshot.resolvedLoad(for: number)?.track, let playing = reading.observedPlaying,
                      let position = snapshot.decks[number]?.elapsed, position.isFinite else { return nil }
                result[number] = Witness(generation: reading.loadGeneration, track: track, playing: playing,
                                         pausedPosition: playing ? nil : position)
            } else {
                guard reading.observedPlaying != true else { return nil }
                result[number] = Witness(generation: reading.loadGeneration, track: nil, playing: nil,
                                         pausedPosition: nil)
            }
        }
        return result
    }

    private func current(_ snapshot: RigReadout) -> RigDeckReading? {
        guard snapshot.source?.sessionId == session, Self.witnesses(snapshot, excluding: deck) == baseline,
              let target = snapshot.freshReading(deck), !target.loadUnknown else { return nil }
        return target
    }

    func refusal() -> RigProtectedLoad.Refusal? {
        guard let snapshot = readout() else { return .deckStale }
        guard Self.unknownDecks(snapshot).isEmpty else { return .restartUnknown }
        guard let target = current(snapshot) else { return .deckStale }
        if target.observedPlaying == true || snapshot.decks[deck]?.playing == true {
            return .playing
        }
        if target.hasLoadedTrack {
            return .occupied
        }
        return target.loadGeneration == generation ? nil : .changed
    }

    enum Receipt { case pending, confirmed, conflict }

    func receipt(for track: BrowserTrack) -> Receipt {
        guard let snapshot = readout(), let target = current(snapshot), generation < UInt64.max,
              target.observedPlaying != true, snapshot.decks[deck]?.playing != true else { return .conflict }
        guard target.hasLoadedTrack else {
            return target.loadGeneration == generation ? .pending : .conflict
        }
        guard target.loadGeneration == generation + 1 else { return .conflict }
        let title = snapshot.decks[deck]?.title
        if let title, title != track.title {
            return .conflict
        }
        if let id = target.trackID, id != track.id {
            return .conflict
        }
        guard target.observedPlaying == false, title != nil, target.trackID != nil else { return .pending }
        return .confirmed
    }
}
