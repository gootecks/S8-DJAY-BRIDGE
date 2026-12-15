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

/// Maps wall time to a public scene. A finished target is never replayed in this
/// session, even if the clock rolls back or the schedule changes and returns.
struct AudienceClock {
    static let celebrationSeconds: TimeInterval = 30
    /// A first look this long after the cue is a late entry, not a live crossing.
    static let lateEntryGraceSeconds: TimeInterval = 2
    /// Countdowns further away than this are treated as a wrong clock.
    static let maximumCountdownSeconds: TimeInterval = 7 * 24 * 3600
    static let maximumTextLength = 200

    private enum Phase {
        case pending
        case eligible
        case showing
    }

    private var target: Date?
    private var phase: Phase?
    /// Only fired or expired target instants are retained, not each time zone or schedule edit.
    private var finished: Set<Date> = []

    init() {}

    /// Disarming or leaving this target ends a visible celebration. An unseen
    /// crossing after a gap must pass the same late-entry check as a first arm.
    mutating func suspend() {
        if let target, phase == .showing {
            finished.insert(target)
        }
        target = nil
        phase = nil
    }

    mutating func scene(
        at now: Date,
        schedule: AudienceSchedule,
        mode: AudienceMode,
        track: PublicTrack?
    ) -> PublicScene {
        scene(at: now, target: schedule.target, latency: schedule.latency, mode: mode, track: track)
    }

    mutating func scene(
        at now: Date,
        target: Date?,
        latency: TimeInterval,
        mode: AudienceMode,
        track: PublicTrack?
    ) -> PublicScene {
        let countdown = countdown(at: now, target: target, latency: latency, visible: mode == .countdown)
        switch mode {
        case .blackout:
            return .blackout
        case .nowPlaying:
            return .nowPlaying(AudienceFeed.clean(track: track, limit: Self.maximumTextLength))
        case .visual:
            return .visual
        case .countdown:
            return countdown
        }
    }

    private mutating func countdown(
        at now: Date, target nextTarget: Date?, latency: TimeInterval, visible: Bool
    ) -> PublicScene {
        if target != nextTarget {
            suspend()
            target = nextTarget
        }
        guard let target, !finished.contains(target) else { return .blackout }
        let elapsed = now.timeIntervalSince(target.addingTimeInterval(-latency))
        let startedLate = phase == nil && elapsed >= Self.lateEntryGraceSeconds
        let interrupted = phase == .showing && !visible
        let rolledBack = elapsed < 0 && (phase == .showing || phase == .eligible)
        if startedLate || elapsed >= Self.celebrationSeconds || interrupted || rolledBack {
            finished.insert(target)
            return .blackout
        }
        if elapsed >= 0 {
            phase = visible ? .showing : .eligible
            return visible ? .celebration : .blackout
        }
        phase = .pending
        guard visible, -elapsed <= Self.maximumCountdownSeconds else { return .blackout }
        return .countdown(Int((-elapsed).rounded(.up)))
    }
}
