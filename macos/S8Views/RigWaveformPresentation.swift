/// Render inputs for one Rig deck. Timing comes from the Rig feed, analysis from independent proof only.
package struct RigWaveformPresentation: Equatable {
    private let reading: LiveWaveformReading
    private let playbackInferred: Bool
    private let cues: [DeckSnapshot.Cue]
    private let zoom: Double
    private let cache: LiveWaveformProofCache?
    private let proofRevision: UInt64?
    private let tiles: [WaveformTile]

    /// Identity must come from the same fresh, resolved observation as the deck snapshot.
    package init(
        deck: DeckSnapshot, sessionID: String?, generation: UInt64?, trackID: String?,
        cache: LiveWaveformProofCache?, zoom: Double
    ) {
        let snapshot = Self.timing(for: deck, generation: generation)
        let key = WaveformProofKey(deck: deck.deck, sessionID: sessionID, generation: generation, trackID: trackID)
        let reading = LiveWaveformReading(snapshot: snapshot, resolvedKey: key)
        self.reading = reading
        cues = deck.cues
        playbackInferred = deck.playbackInferred && (snapshot.state == .playing || snapshot.state == .paused)
        let range = WaveformSnapshot.zoomRange
        self.zoom = zoom.isFinite ? min(range.upperBound, max(range.lowerBound, zoom)) : 8
        let resolvedCache = reading.proofKey == nil ? nil : cache
        self.cache = resolvedCache
        let proof = resolvedCache?.latest(for: reading)
        let verified = proof?.tiles ?? []
        // Capture the revision and its immutable COW array together; never read a newer proof in render().
        tiles = verified
        proofRevision = verified.isEmpty ? nil : proof?.revision
    }

    package static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.reading == rhs.reading && lhs.playbackInferred == rhs.playbackInferred && lhs.zoom == rhs.zoom
            && lhs.cache === rhs.cache && lhs.proofRevision == rhs.proofRevision && lhs.cues == rhs.cues
    }

    /// Nil when the current load has no usable verified analysis, even if its track ID resolved.
    package var verifiedDetailRevision: UInt64? {
        proofRevision
    }

    /// Only the full-track overview from this load's verified tile bundle.
    package var verifiedOverviewSampleCount: Int {
        tiles.first?.overview?.count ?? 0
    }

    package func verifiedOverviewLevel(at index: Int) -> Double {
        guard let peak = tiles.first?.overview?[index] else { return 0 }
        return Double(max(abs(Int(peak.minimum)), abs(Int(peak.maximum)))) / 32768
    }

    package func render() -> Bitmap {
        WaveformPanel.render(
            reading, verified: tiles, zoomSeconds: zoom, playbackInferred: playbackInferred, cues: cues
        )
    }

    private static func timing(for deck: DeckSnapshot, generation: UInt64?) -> WaveformSnapshot {
        // Rig blanks revoked decks and provides no transport fields for unknown or unloaded states.
        switch deck.notice {
        case "Deck telemetry stale": return WaveformSnapshot(liveDeck: deck.deck, state: .stale)
        case "No track loaded": return WaveformSnapshot(liveDeck: deck.deck, state: .unloaded)
        case "Deck state unknown", "No live deck data": return WaveformSnapshot(liveDeck: deck.deck, state: .unknown)
        default: break
        }
        let duration = deck.duration.flatMap { $0 > 0 && $0 < Double(Int.max) ? $0 : nil }
        let elapsed = deck.elapsed.flatMap { seconds -> Double? in
            guard seconds >= 0, seconds < Double(Int.max), duration.map({ seconds <= $0 }) != false else { return nil }
            return seconds
        }
        let hasLoad = generation != nil || deck.hasTrack || deck.notice == "Track metadata unavailable"
        guard hasLoad || elapsed != nil || duration != nil || deck.playing || deck.playbackInferred else {
            return WaveformSnapshot(liveDeck: deck.deck, state: .unknown)
        }
        return WaveformSnapshot(liveDeck: deck.deck, state: deck.playing ? .playing : .paused,
                                time: elapsed, duration: duration)
    }
}
