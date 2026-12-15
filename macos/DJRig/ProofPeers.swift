#if DEBUG
    import Foundation

    /// Fingerprint each peer's resolved load and observed transport, never its display label alone.
    struct ProofPeers {
        let feed: RigFeed
        let session: String
        let generation: UInt64
        let baseline: [String: String]

        init(_ feed: RigFeed) throws {
            let snapshot = feed.snapshot()
            guard let session = snapshot.source?.sessionId, let peers = Self.witnesses(snapshot),
                  let target = snapshot.freshReading(2), !target.loadUnknown, !target.hasLoadedTrack
            else {
                throw ProofFailure("Require live telemetry: A/C/D resolved and paused, B unloaded")
            }
            self.feed = feed
            self.session = session
            generation = target.loadGeneration
            baseline = peers
        }

        static func witnesses(_ snapshot: RigReadout) -> [String: String]? {
            var result = [String: String]()
            for (number, name) in [(1, "deckAState"), (3, "deckCState"), (4, "deckDState")] {
                guard let load = snapshot.resolvedLoad(for: number),
                      snapshot.freshReading(number)?.observedPlaying == false,
                      let position = snapshot.decks[number]?.elapsed, position.isFinite else { return nil }
                let key = "\(load.session):\(load.generation):\(load.track):\(position.bitPattern)"
                result[name] = ProofFile.hash(Data(key.utf8))
            }
            return result
        }

        func current() -> RigDeckReading? {
            let snapshot = feed.snapshot()
            guard snapshot.source?.sessionId == session, Self.witnesses(snapshot) == baseline,
                  let target = snapshot.freshReading(2), !target.loadUnknown else { return nil }
            return target
        }

        func safeToLoad() -> Bool {
            guard let target = current() else { return false }
            return !target.hasLoadedTrack && target.loadGeneration == generation
        }

        func loadedAndPaused() -> Bool {
            guard let target = current(), target.hasLoadedTrack, generation < UInt64.max else { return false }
            return target.loadGeneration == generation + 1 && target.observedPlaying == false
        }
    }
#endif
