#if DEBUG
    import Foundation

    /// Only digests and opaque identifiers cross the offline classifier boundary.
    @MainActor
    final class ProofRecord {
        private typealias Fields = [String: Any]
        private let directory: URL
        private let selection: ProofSelection
        private let djay: ProofDjay
        private let peers: ProofPeers
        private var request = Fields()
        private let observer = UUID().uuidString
        private let limit = 5000

        init(selection: ProofSelection, djay: ProofDjay, peers: ProofPeers, directory: URL) {
            self.selection = selection
            self.djay = djay
            self.peers = peers
            self.directory = directory
        }

        private func recording(_ file: ProofFile) -> Fields {
            ["locator": file.locator, "content": file.digest]
        }

        private var row: Fields {
            ["source": "localFile", "scope": ProofFile.hash(Data(selection.scope.utf8)), "revision": selection.revision,
             "occurrence": ProofFile.hash(Data(selection.occurrence.utf8)), "recording": recording(selection.file)]
        }

        private var focus: Fields {
            ["pid": djay.pid, "window": String(djay.windowID), "epoch": djay.epoch]
        }

        private var check: Fields {
            var result: Fields = ["selection": row, "focus": focus, "layout": "twoDecks", "deck": 2,
                                  "visible": true, "occupancy": "empty", "pause": true, "protect": true,
                                  "sourceAvailable": true, "readableFile": true]
            result.merge(peers.baseline) { current, _ in current }
            return result
        }

        func confirm() throws {
            request["confirmed"] = check
            try save("confirmed")
        }

        func arm(_ payload: ProofFile) throws {
            request["current"] = check
            let witness: Fields = ["id": observer, "armedBeforeDispatch": true, "deadlineMilliseconds": limit]
            let handoff: Fields = ["selection": row, "focus": focus, "focusUninterrupted": true,
                                   "payload": recording(payload), "payloadIndependent": true,
                                   "targetDeck": 2, "targetVisible": true, "receiverVerified": true,
                                   "observer": witness]
            request["handoff"] = handoff
            try save("armed")
        }

        func complete(_ receipt: ArtworkReceipt, elapsed: UInt64) throws {
            guard let final = ProofPeers.witnesses(peers.feed.snapshot()), final == peers.baseline else {
                throw ProofFailure("Lost peer evidence")
            }
            let artwork: Fields = ["deck": 2, "recording": recording(receipt.file), "sequence": receipt.sequence,
                                   "before": receipt.before, "after": receipt.after, "itemCount": 1,
                                   "rejectedDrop": true, "focusUninterrupted": true]
            var outcome: Fields = ["status": "observed", "deck": 2, "observerID": observer, "dispatchCount": 1,
                                   "paused": true, "artwork": artwork, "elapsedMilliseconds": elapsed,
                                   "deadlineMilliseconds": limit]
            outcome.merge(final) { current, _ in current }
            request["outcome"] = outcome
            try save("receipt")
        }

        private func save(_ name: String) throws {
            let bytes = try JSONSerialization.data(withJSONObject: request, options: [.prettyPrinted, .sortedKeys])
            try bytes.write(to: directory.appendingPathComponent("\(name).json"), options: .withoutOverwriting)
        }
    }
#endif
