import S8Views

extension HubFrame {
    struct PhrasePair: Decodable {
        static let maximumAge = 150.0
        private static let tolerance = 0.125

        let referenceDeck: Int
        let incomingDeck: Int
        let referenceLoadGeneration: UInt64
        let incomingLoadGeneration: UInt64
        let locked: Bool
        let offsetBeats: Double
        let toleranceBeats: Double
        let ageMs: Double

        static func usable(_ pairs: [Self]) -> [Self]? {
            guard (1 ... 3).contains(pairs.count), Set(pairs.lazy.map(\.referenceDeck)).count == pairs.count
            else { return nil }
            return pairs
        }

        var valid: Bool {
            (1 ... 4).contains(referenceDeck) && referenceDeck != incomingDeck
                && referenceLoadGeneration > 0 && incomingLoadGeneration > 0
                && ageMs >= 0 && ageMs < Self.maximumAge && offsetBeats.isFinite
                && toleranceBeats == Self.tolerance && locked == (abs(offsetBeats) <= toleranceBeats)
        }
    }
}

extension HubFrame.Deck {
    /// Other transitions do not independently revoke timing on the reference deck.
    enum Transition: String, Decodable { case seek, loop, wrap, load, eject, stale }
}

struct RigPhraseLockReading: Equatable {
    let incoming: Int
    let reference: Int
    let presentation: RigPhraseLock
    let expiresAt: Double
}

extension RigReadout {
    func phraseLock(incoming: Int, reference: Int, at now: Double) -> RigPhraseLock? {
        phraseLocks.first { $0.incoming == incoming && $0.reference == reference && now < $0.expiresAt }?.presentation
    }
}

extension RigFeedState.Slot {
    func phraseBreak(after previous: Self?) -> Bool {
        guard let reading, reading.state == .playing, reading.loopActive != true else { return true }
        guard let previous else { return reading.transition != nil }
        return reading.transition != nil || generation != previous.generation
            || reading.resolvedTrackID != previous.reading?.resolvedTrackID
    }

    var phraseDeckExpiry: Double? {
        guard reading?.state == .playing, reading?.loopActive != true else { return nil }
        return observation.map { $0 + RigFeedState.maxObservationAge }
    }
}

extension RigFeedState {
    static func phraseLocks(_ slots: [Int: Slot], at now: Double) -> [RigPhraseLockReading] {
        var readings: [RigPhraseLockReading] = []
        for incoming in 1 ... 4 {
            guard let slot = slots[incoming], let pairs = slot.reading?.phraseLock,
                  let incomingExpiry = slot.phraseDeckExpiry, now < incomingExpiry
            else { continue }
            for pair in pairs where pair.valid && pair.incomingDeck == incoming {
                guard pair.incomingLoadGeneration == slot.generation,
                      let reference = slots[pair.referenceDeck], let referenceExpiry = reference.phraseDeckExpiry,
                      pair.referenceLoadGeneration == reference.generation,
                      reference.phraseBarrier.map({ $0 < slot.timing.sequence }) != false,
                      pair.ageMs <= slot.timing.published
                else { continue }
                // The producer and client share a monotonic clock. Transport time spends this same budget.
                let expiresAt = min(
                    slot.timing.published - pair.ageMs + HubFrame.PhrasePair.maximumAge,
                    incomingExpiry, referenceExpiry
                )
                guard now < expiresAt else { continue }
                readings.append(RigPhraseLockReading(
                    incoming: incoming, reference: pair.referenceDeck,
                    presentation: pair.locked ? .locked : .offset(pair.offsetBeats), expiresAt: expiresAt
                ))
            }
        }
        return readings
    }
}
