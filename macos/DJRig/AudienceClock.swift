import Foundation

/// Venue wall-time schedule for the New Year cue. Uses no beats, network or metadata.
struct AudienceSchedule: Codable, Equatable, Sendable {
    static let maximumLatencyMilliseconds = 10000

    var timeZoneID: String
    var latencyMilliseconds: Int

    /// Local midnight starting 2027-01-01 in the venue zone; nil for an unknown zone.
    var target: Date? {
        guard let zone = TimeZone(identifier: timeZoneID) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = DateComponents(year: 2027, month: 1, day: 1, hour: 0, minute: 0, second: 0)
        return calendar.date(from: parts)
    }

    /// Measured display delay, bounded. Negative or absurd values never move the cue.
    var latency: TimeInterval {
        let bounded = min(max(latencyMilliseconds, 0), Self.maximumLatencyMilliseconds)
        return TimeInterval(bounded) / 1000
    }

    /// Instant the celebration is sent so it lands on the display at the target.
    var cue: Date? {
        target?.addingTimeInterval(-latency)
    }
}

/// Maps wall time to a public scene. A latch per target guarantees one celebration
/// across rearming, delay changes, clock rollback, reconnects and expiry.
struct AudienceClock {
    static let celebrationSeconds: TimeInterval = 30
    /// A first look this long after the cue is a late entry, not a live crossing.
    static let lateEntryGraceSeconds: TimeInterval = 2
    /// Countdowns further away than this are treated as a wrong clock.
    static let maximumCountdownSeconds: TimeInterval = 7 * 24 * 3600
    static let maximumTextLength = 200
    static let maximumLatches = 16

    private enum Phase {
        case pending
        case celebrating
        case finished
    }

    private struct Latch {
        let target: Date
        var phase: Phase
    }

    private var latches: [Latch] = []

    init() {}

    mutating func scene(
        at now: Date,
        schedule: AudienceSchedule,
        mode: AudienceMode,
        track: PublicTrack?
    ) -> PublicScene {
        let phase = observe(now: now, schedule: schedule)
        switch mode {
        case .blackout:
            return .blackout
        case .nowPlaying:
            return .nowPlaying(Self.sanitized(track))
        case .visual:
            return .visual
        case .countdown:
            return countdownScene(at: now, schedule: schedule, phase: phase)
        }
    }

    private func countdownScene(at now: Date, schedule: AudienceSchedule, phase: Phase?) -> PublicScene {
        guard let cue = schedule.cue, let phase else { return .blackout }
        switch phase {
        case .finished:
            return .blackout
        case .celebrating:
            return .celebration
        case .pending:
            let remaining = cue.timeIntervalSince(now)
            guard remaining > 0, remaining <= Self.maximumCountdownSeconds else { return .blackout }
            return .countdown(Int(remaining.rounded(.up)))
        }
    }

    /// Advances the latch for the schedule's target on every call, whatever the mode,
    /// so a manual override cannot hide a crossing or let it repeat afterwards.
    private mutating func observe(now: Date, schedule: AudienceSchedule) -> Phase? {
        guard let target = schedule.target, let cue = schedule.cue else { return nil }
        let end = cue.addingTimeInterval(Self.celebrationSeconds)
        guard let index = latches.firstIndex(where: { $0.target == target }) else {
            let first: Phase = if now < cue {
                .pending
            } else if now < cue.addingTimeInterval(Self.lateEntryGraceSeconds) {
                .celebrating
            } else {
                .finished
            }
            latches.append(Latch(target: target, phase: first))
            if latches.count > Self.maximumLatches {
                latches.removeFirst()
            }
            return first
        }
        let next: Phase = switch latches[index].phase {
        case .pending:
            if now >= end {
                .finished
            } else {
                now >= cue ? .celebrating : .pending
            }
        case .celebrating:
            (now >= end || now < cue) ? .finished : .celebrating
        case .finished:
            .finished
        }
        latches[index].phase = next
        return next
    }

    private static func sanitized(_ track: PublicTrack?) -> PublicTrack? {
        guard let track else { return nil }
        let title = String(track.title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maximumTextLength))
        let artist = String(track.artist.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maximumTextLength))
        guard !title.isEmpty else { return nil }
        return PublicTrack(title: title, artist: artist)
    }
}
