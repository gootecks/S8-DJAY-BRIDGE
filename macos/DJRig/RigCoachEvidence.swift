/// Session-local proof for the explicit Coach pair, never a transported deck observation.
struct RigCoachEvidence {
    private var overlap: Overlap?
    /// The observation time reconstructed from a snapshot's age can jitter across clock reads.
    private static let clockTolerance = 5.0

    func hasClash(on deck: Int) -> Bool {
        guard let overlap, overlap.left.sustained, overlap.right.sustained else { return false }
        return deck == overlap.left.last.identity.deck || deck == overlap.right.last.identity.deck
    }

    mutating func observe(_ state: SessionState, pair: (left: Int, right: Int), running: Bool, now: Double) {
        guard running, state.health == "Live", pair.left != pair.right,
              let left = Sample(state.decks[pair.left], now: now), let right = Sample(state.decks[pair.right], now: now)
        else {
            overlap = nil
            return
        }
        if var current = overlap, current.left.advance(left), current.right.advance(right) {
            overlap = current
        } else {
            let start = max(left.time, right.time)
            overlap = Overlap(left: Run(left, since: start), right: Run(right, since: start))
        }
    }

    private struct Overlap {
        var left: Run
        var right: Run
    }

    private struct Beat: Equatable {
        let bar: Int
        let number: Int

        func follows(_ previous: Self) -> Bool {
            previous.number == 4
                ? number == 1 && bar - previous.bar == 1
                : bar == previous.bar && number == previous.number + 1
        }
    }

    private struct Sample {
        let identity: SessionState.TrackIdentity
        let trackID: String?
        let time: Double
        let position: Double
        let period: Double
        let beat: Beat

        var maxGap: Double {
            min(500, period)
        }

        init?(_ deck: SessionState.Deck?, now: Double) {
            guard let track = deck?.track, let age = deck?.reading?.ageMilliseconds else { return nil }
            let snapshot = track.evidence.snapshot
            guard track.evidence.observedPlaying == true, snapshot.playing, !snapshot.playbackInferred,
                  let coach = snapshot.coach, coach.audible == true,
                  let fader = coach.lineFader, fader > 0, let bass = coach.bass, bass > 0,
                  let bpm = coach.bpm, let bar = coach.bar, let beat = coach.beat,
                  let position = snapshot.elapsed, position.isFinite, position >= 0
            else { return nil }
            let period = 60000 / bpm
            guard period.isFinite, age < min(500, period), now.isFinite else { return nil }
            identity = track.identity
            trackID = track.evidence.trackID
            time = now - age
            self.position = position
            self.period = period
            self.beat = Beat(bar: bar, number: beat)
        }
    }

    private struct Run {
        let start: Double
        var last: Sample
        var lastBeatAt: Double
        var lastMotionAt: Double
        var hasBaseline: Bool
        var beatSteps = 0

        var sustained: Bool {
            beatSteps == 3
        }

        init(_ sample: Sample, since start: Double) {
            self.start = start
            last = sample
            lastBeatAt = sample.time
            lastMotionAt = sample.time
            hasBaseline = sample.time >= start
        }

        mutating func advance(_ sample: Sample) -> Bool {
            let delta = sample.time - last.time
            guard sample.identity == last.identity, sample.trackID == last.trackID,
                  delta >= -clockTolerance, delta < min(last.maxGap, sample.maxGap)
            else { return false }
            if delta <= clockTolerance {
                return sample.beat == last.beat && sample.position == last.position
            }

            let period = max(sample.period, last.period)
            let travelled = sample.position - last.position
            // Backward motion, a jumped position or skipped phase is not continuous playback.
            guard travelled >= 0, travelled <= delta / 500 + 0.1,
                  sample.time - lastBeatAt <= period * 1.5,
                  sample.time - lastMotionAt <= period * 1.5
            else { return false }
            if !hasBaseline {
                // Don't count the older member's phase from before both gates were open.
                hasBaseline = sample.time >= start
                lastBeatAt = sample.time
            } else if sample.beat != last.beat {
                guard sample.beat.follows(last.beat),
                      beatSteps == 0 || sample.time - lastBeatAt >= period / 2
                else { return false }
                // Three consecutive crossings guarantee more than two beats from an arbitrary starting phase.
                beatSteps = min(3, beatSteps + 1)
                lastBeatAt = sample.time
            }
            if travelled > 0 {
                lastMotionAt = sample.time
            }
            last = sample
            return true
        }
    }
}
