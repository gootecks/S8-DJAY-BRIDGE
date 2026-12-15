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

    init(deck: Int, readout: @escaping RigProtectedLoad.Readout) throws {
        guard let snapshot = readout(), let session = snapshot.source?.sessionId,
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

    func current() -> RigDeckReading? {
        guard let snapshot = readout(), snapshot.source?.sessionId == session,
              Self.witnesses(snapshot, excluding: deck) == baseline,
              let target = snapshot.freshReading(deck), !target.loadUnknown else { return nil }
        return target
    }

    func refusal() -> RigProtectedLoad.Refusal? {
        guard let target = current() else { return .deckStale }
        if target.observedPlaying == true {
            return .playing
        }
        if target.hasLoadedTrack {
            return .occupied
        }
        return target.loadGeneration == generation ? nil : .changed
    }

    func safeToLoad() -> Bool {
        refusal() == nil
    }

    func loadedAndPaused() -> Bool {
        guard let target = current(), target.hasLoadedTrack, generation < UInt64.max else { return false }
        return target.loadGeneration == generation + 1 && target.observedPlaying == false
    }
}
