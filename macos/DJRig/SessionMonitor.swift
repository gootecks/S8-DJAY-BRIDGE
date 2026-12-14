import Foundation
import S8Views

/// Bounded, deterministic record of what the app's own polling saw. It reports sampling gaps, source
/// observation age and position continuity separately. None of it measures hardware or audio latency.
struct SessionMonitor: Equatable {
    static let decks = [1, 2, 3, 4]
    static let eventCapacity = 24
    /// A poll interval longer than this is a gap in this app's sampling, not a source delay.
    static let samplingGapThreshold = 1.0
    /// Position error, in seconds, tolerated before a jump counts as a seek.
    static let seekTolerance = 1.0
    static let motionThreshold = 0.05
    /// Confirmed playback without position motion for this long is reported once.
    static let stalledAfter = 3.0

    enum Availability: Equatable { case missing, stale, unknown, noTrack, fresh }

    enum Evidence: Equatable {
        case confirmedPlaying, confirmedPaused, inferredPlaying, inferredPaused, unknown

        var isPlaying: Bool? {
            switch self {
            case .confirmedPlaying, .inferredPlaying: true
            case .confirmedPaused, .inferredPaused: false
            case .unknown: nil
            }
        }

        var isConfirmed: Bool {
            self == .confirmedPlaying || self == .confirmedPaused
        }
    }

    enum Motion: Equatable { case unknown, still, moving }

    enum Kind: Equatable {
        case samplingGap(seconds: Double)
        case sourceChanged
        case loadChanged
        case seek(delta: Double)
        case paused
        case resumed
        case stalledPlayback
        case stale
        case recovered
        case unavailable
    }

    struct Event: Equatable {
        let sequence: Int
        let deck: Int?
        let time: Double
        let kind: Kind
    }

    struct Sampling: Equatable {
        var samples = 0
        var lastInterval: Double?
        var longestInterval = 0.0
        var gaps = 0
    }

    struct DeckStats: Equatable {
        var availability = Availability.missing
        var source: String?
        var generation: UInt64?
        var ageMilliseconds: Double?
        var longestAgeMilliseconds: Double?
        var evidence = Evidence.unknown
        var position: Double?
        var motion = Motion.unknown
        var observations = 0
        var seeks = 0
        var lastSeekDelta: Double?
        var loadChanges = 0
        var sourceChanges = 0
        var pauses = 0
        var staleTransitions = 0
        /// Clock time of the last fresh sample that advanced the position.
        fileprivate var lastMotion: Double?
        fileprivate var reportedStall = false
        fileprivate var sampledAt: Double?
    }

    private(set) var sampling = Sampling()
    private(set) var stats = Dictionary(uniqueKeysWithValues: SessionMonitor.decks.map { ($0, DeckStats()) })
    private(set) var events: [Event] = []
    private(set) var sourceIdentifier: String?
    private(set) var sourceAgeMilliseconds: Double?
    private(set) var sourceState = HubFrame.SourceState.unknown
    private(set) var lastSampleTime: Double?
    private var nextSequence = 0

    mutating func reset() {
        self = SessionMonitor()
    }

    /// `now` is seconds from any monotonic clock; only differences are used.
    mutating func observe(_ readout: RigReadout, at now: Double) {
        if let last = lastSampleTime, now >= last {
            let interval = now - last
            sampling.lastInterval = interval
            sampling.longestInterval = max(sampling.longestInterval, interval)
            if interval > Self.samplingGapThreshold {
                sampling.gaps += 1
                append(nil, now, .samplingGap(seconds: interval))
            }
        }
        sampling.samples += 1
        lastSampleTime = now
        sourceIdentifier = readout.source?.sessionId
        sourceAgeMilliseconds = readout.source?.observationAgeMilliseconds
        sourceState = readout.source?.state ?? .unknown
        for deck in Self.decks {
            observeDeck(deck, readout, now)
        }
    }

    private mutating func observeDeck(_ deck: Int, _ readout: RigReadout, _ now: Double) {
        let previous = stats[deck] ?? DeckStats()
        var current = previous
        let reading = readout.deckReadings[deck]
        let availability = Self.availability(reading, source: readout.source)
        let fresh = availability == .fresh
        let snapshot = fresh ? readout.decks[deck] : nil

        current.availability = availability
        current.ageMilliseconds = reading?.observationAgeMilliseconds
        if let age = current.ageMilliseconds {
            current.longestAgeMilliseconds = max(current.longestAgeMilliseconds ?? age, age)
        }
        current.evidence = fresh ? Self.evidence(reading, snapshot) : .unknown
        current.position = snapshot?.position
        if reading != nil {
            current.observations += 1
        }

        var pending = Self.availabilityEvents(&current, previous: previous)
        // Identity is kept while a deck is unavailable, so a recovery with the same track is not a load change.
        let sameIdentity = Self.updateIdentity(
            &current, previous: previous, reading: fresh ? reading : nil, source: readout.source?.sessionId,
            pending: &pending
        )
        Self.updateMotion(&current, previous: previous, pending: &pending, sameIdentity: sameIdentity, now: now)
        if sameIdentity {
            Self.playbackEvents(&current, previous: previous, pending: &pending)
        }
        current.sampledAt = now
        stats[deck] = current
        for kind in pending {
            append(deck, now, kind)
        }
    }

    private static func evidence(_ reading: RigDeckReading?, _ snapshot: DeckSnapshot?) -> Evidence {
        if let playing = reading?.observedPlaying {
            return playing ? .confirmedPlaying : .confirmedPaused
        }
        guard let snapshot, snapshot.hasTrack else { return .unknown }
        return snapshot.playing ? .inferredPlaying : .inferredPaused
    }

    private static func availabilityEvents(_ current: inout DeckStats, previous: DeckStats) -> [Kind] {
        switch (previous.availability, current.availability) {
        case (.fresh, .stale):
            current.staleTransitions += 1
            return [.stale]
        case (.fresh, .missing), (.fresh, .unknown), (.fresh, .noTrack):
            return [.unavailable]
        case (.stale, .fresh), (.missing, .fresh), (.unknown, .fresh), (.noTrack, .fresh):
            return previous.generation == nil ? [] : [.recovered]
        default:
            return []
        }
    }

    /// Returns whether this sample continues the same source and load as the last fresh one.
    private static func updateIdentity(
        _ current: inout DeckStats, previous: DeckStats, reading: RigDeckReading?, source: String?,
        pending: inout [Kind]
    ) -> Bool {
        guard let reading else { return false }
        defer {
            current.source = source
            current.generation = reading.loadGeneration
        }
        guard let oldGeneration = previous.generation else { return false }
        if previous.source != source {
            current.sourceChanges += 1
            pending.append(.sourceChanged)
            return false
        }
        if oldGeneration != reading.loadGeneration {
            current.loadChanges += 1
            pending.append(.loadChanged)
            return false
        }
        return true
    }

    private static func playbackEvents(_ current: inout DeckStats, previous: DeckStats, pending: inout [Kind]) {
        guard let was = previous.evidence.isPlaying, let isNow = current.evidence.isPlaying, was != isNow else {
            return
        }
        if isNow {
            pending.append(.resumed)
        } else {
            current.pauses += 1
            pending.append(.paused)
        }
    }

    private static func updateMotion(
        _ current: inout DeckStats, previous: DeckStats, pending: inout [Kind], sameIdentity: Bool, now: Double
    ) {
        guard let position = current.position else {
            current.motion = .unknown
            current.lastMotion = nil
            current.reportedStall = false
            return
        }
        // A baseline needs a fresh previous sample with the same track and a position.
        guard sameIdentity, previous.availability == .fresh, let before = previous.position,
              let sampled = previous.sampledAt, now >= sampled
        else {
            current.motion = .unknown
            current.lastMotion = now
            current.reportedStall = false
            return
        }
        let wall = now - sampled
        let delta = position - before
        let couldPlay = previous.evidence.isPlaying == true || current.evidence.isPlaying == true
        let upper = couldPlay ? wall : 0
        if delta < -seekTolerance || delta > upper + seekTolerance {
            current.seeks += 1
            current.lastSeekDelta = delta
            current.motion = .unknown
            current.lastMotion = now
            current.reportedStall = false
            pending.append(.seek(delta: delta))
            return
        }
        if abs(delta) > motionThreshold {
            current.motion = .moving
            current.lastMotion = now
            current.reportedStall = false
        } else {
            current.motion = .still
            guard current.evidence == .confirmedPlaying, previous.evidence == .confirmedPlaying else {
                // Time spent not confirmed playing never counts toward a stall, and resuming starts a new one.
                current.lastMotion = now
                current.reportedStall = false
                return
            }
            // Stillness across a sampling gap is unobserved: the stall timer restarts instead of firing on resume.
            current.lastMotion = wall > samplingGapThreshold ? now : (previous.lastMotion ?? now)
            current.reportedStall = previous.reportedStall
            let stalled = now - (current.lastMotion ?? now) >= stalledAfter
            if !current.reportedStall, stalled {
                current.reportedStall = true
                pending.append(.stalledPlayback)
            }
        }
    }

    private static func availability(_ reading: RigDeckReading?, source: RigSourceReading?) -> Availability {
        guard let reading else { return .missing }
        guard let source, source.state == .receiving, let age = reading.observationAgeMilliseconds,
              age >= 0, age < RigFeedState.maxObservationAge
        else {
            return .stale
        }
        if reading.loadUnknown {
            return .unknown
        }
        return reading.hasLoadedTrack ? .fresh : .noTrack
    }

    private mutating func append(_ deck: Int?, _ time: Double, _ kind: Kind) {
        nextSequence += 1
        events.append(Event(sequence: nextSequence, deck: deck, time: time, kind: kind))
        if events.count > Self.eventCapacity {
            events.removeFirst(events.count - Self.eventCapacity)
        }
    }
}
