import Foundation

/// Playback evidence the controls may branch on. Anything stale, inferred or unknown is nil, never a guess.
enum PerformanceEvidence {
    /// The observed playing state of `deck`, or nil unless the reading is live, fresh and observed.
    ///
    /// `sampledAt` and `now` are monotonic uptimes in seconds. The reading's own age was measured when
    /// it was sampled, so the time since then counts against its freshness too.
    static func playing(deck: Int, readout: RigReadout, sampledAt: TimeInterval?, now: TimeInterval) -> Bool? {
        guard readout.health == "Live", readout.source?.state == .receiving,
              let sampledAt, now >= sampledAt,
              let reading = readout.deckReadings[deck], reading.hasLoadedTrack, !reading.loadUnknown,
              let age = reading.observationAgeMilliseconds, age >= 0,
              age + (now - sampledAt) * 1000 < RigFeedState.maxObservationAge
        else { return nil }
        return reading.observedPlaying
    }
}
