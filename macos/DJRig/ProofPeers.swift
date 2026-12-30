import Foundation

/// Track untargeted decks by load generation and exact resolved ID, not display titles.
@MainActor
struct ProofPeers {
    typealias Refusal = RigProtectedLoad.Refusal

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
            guard let reading = snapshot.deckReadings[deck], reading.loadUnknown, !reading.hasLoadedTrack,
                  snapshot.decks[deck]?.notice != "Deck telemetry stale",
                  snapshot.freshReading(deck) != nil || snapshot.decks[deck]?.notice == "Deck state unknown"
            else { return nil }
            return deckLetter(deck)
        }.joined(separator: "/")
    }

    init(deck: Int, readout: @escaping RigProtectedLoad.Readout) throws(Refusal) {
        let initial = readout()
        let unknown = Self.unknownDecks(initial)
        guard unknown.isEmpty else { throw Refusal.restartUnknown(unknown) }
        guard let snapshot = initial, let session = snapshot.source?.sessionId,
              let target = snapshot.freshReading(deck), !target.loadUnknown
        else { throw RigProtectedLoad.Refusal.deckStale }
        if target.observedPlaying == true || snapshot.decks[deck]?.playing == true {
            throw RigProtectedLoad.Refusal.playing
        }
        guard !target.hasLoadedTrack else { throw RigProtectedLoad.Refusal.occupied }
        baseline = try Self.witnesses(snapshot, excluding: deck)
        self.deck = deck
        self.readout = readout
        self.session = session
        generation = target.loadGeneration
    }

    static func witnesses(_ snapshot: RigReadout, excluding deck: Int) throws(Refusal) -> [Int: Witness] {
        var result: [Int: Witness] = [:]
        for number in 1 ... 4 where number != deck {
            guard let reading = snapshot.freshReading(number) else { throw .peer(number, .stale) }
            if reading.loadUnknown {
                throw reading.hasLoadedTrack ? .peer(number, .identityUnknown) : .restartUnknown(deckLetter(number))
            }
            if reading.hasLoadedTrack {
                // djay reports play state only on load or eject, so a peer that has played is known
                // only from djaykit's motion inference. The witness still catches any later change.
                guard let playing = reading.observedPlaying ?? reading.transportPlaying else {
                    throw .peer(number, .playUnobserved)
                }
                guard let track = snapshot.resolvedLoad(for: number)?.track else {
                    throw .peer(number, .identityUnknown)
                }
                guard let position = snapshot.decks[number]?.elapsed, position.isFinite else {
                    throw .peer(number, .positionUnknown)
                }
                result[number] = Witness(generation: reading.loadGeneration, track: track, playing: playing,
                                         pausedPosition: playing ? nil : position)
            } else {
                guard reading.observedPlaying != true else { throw .peer(number, .emptyPlaying) }
                result[number] = Witness(generation: reading.loadGeneration, track: nil, playing: nil,
                                         pausedPosition: nil)
            }
        }
        return result
    }

    private func current(_ snapshot: RigReadout) throws(Refusal) -> RigDeckReading {
        let unknown = Self.unknownDecks(snapshot)
        guard unknown.isEmpty else { throw .restartUnknown(unknown) }
        guard snapshot.source?.sessionId == session, let target = snapshot.freshReading(deck),
              !target.loadUnknown else { throw .deckStale }
        let peers = try Self.witnesses(snapshot, excluding: deck)
        for number in 1 ... 4 where peers[number] != baseline[number] {
            throw .peer(number, .changed)
        }
        return target
    }

    func refusal() -> Refusal? {
        guard let snapshot = readout() else { return .deckStale }
        let target: RigDeckReading
        do {
            target = try current(snapshot)
        } catch {
            return error
        }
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
        guard let snapshot = readout(), let target = try? current(snapshot), generation < UInt64.max,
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
