import Darwin
import Foundation

/// CPython time.monotonic() on Darwin wraps mach_absolute_time(), not a wall clock or sleep-inclusive clock.
package enum LiveWaveformClock {
    private static let millisecondsPerTick: Double = {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        return Double(timebase.numer) / Double(timebase.denom) / 1_000_000
    }()

    package static func now() -> Double {
        Double(mach_absolute_time()) * millisecondsPerTick
    }
}

struct WaveformLoadKey: Hashable {
    let sessionId: String
    let deck: Int
    let loadGeneration: UInt64
}

struct WaveformProofKey: Hashable {
    let load: WaveformLoadKey
    let trackId: String

    init?(deck: Int, sessionID: String?, generation: UInt64?, trackID: String?) {
        guard let sessionID, isLowercaseHex(sessionID, length: 32),
              let generation, let trackID, !trackID.isEmpty else { return nil }
        load = WaveformLoadKey(sessionId: sessionID, deck: deck, loadGeneration: generation)
        trackId = trackID
    }
}

package struct LiveWaveformReading: Equatable {
    let snapshot: WaveformSnapshot
    let proofKey: WaveformProofKey?

    init(snapshot: WaveformSnapshot, resolvedKey: WaveformProofKey? = nil) {
        self.snapshot = snapshot
        proofKey = (snapshot.state == .paused || snapshot.state == .playing) && snapshot.progress != nil
            ? resolvedKey : nil
    }
}

struct LiveWaveformFrame: Decodable {
    enum State: String, Decodable { case unknown, receiving, stale }

    enum Transition: String, Decodable {
        case snapshot, motion, playback, seek, loop, wrap, load, eject, metadata, stale, recovered
    }

    struct Deck: Decodable {
        let deck: Int
        let loadGeneration: UInt64
        let transition: Transition
        let state: WaveformSnapshot.State
        let loaded: Bool?
        let playing: Bool?
        let time: Double?
        let duration: Double?
        let identity: WaveformSnapshot.Identity
        let trackId: String?

        var valid: Bool {
            (1 ... 4).contains(deck) && time.map { $0.isFinite && $0 >= 0 } != false
                && duration.map { $0.isFinite && $0 > 0 } != false
                && (state != .playing || (loaded == true && playing == true))
                && (state != .paused || (loaded == true && playing == false))
                && (state != .unloaded || loaded == false)
                && (state != .stale || loaded == nil)
                && (identity != .resolved || (trackId?.isEmpty == false && loaded == true))
                && (identity == .resolved || trackId == nil)
        }
    }

    enum Payload { case source(State), deck(Deck) }
    private enum Keys: String, CodingKey {
        case schema, type, sessionId, sequence, publishedMonotonicMs, publishedAt, observationAgeMs, state
    }

    let sessionId: String
    let sequence: UInt64
    let published: Double
    let observationAge: Double?
    let payload: Payload

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: Keys.self)
        let schema = try fields.decode(String.self, forKey: .schema)
        sessionId = try fields.decode(String.self, forKey: .sessionId)
        sequence = try fields.decode(UInt64.self, forKey: .sequence)
        published = try fields.decode(Double.self, forKey: .publishedMonotonicMs)
        let wallTime = try fields.decode(Double.self, forKey: .publishedAt)
        observationAge = try fields.decode(Double?.self, forKey: .observationAgeMs)
        guard schema == "deck-state/2", isLowercaseHex(sessionId, length: 32), sequence > 0,
              published.isFinite, published >= 0, wallTime.isFinite,
              observationAge.map({ $0.isFinite && $0 >= 0 }) != false
        else {
            throw DecodingError.dataCorruptedError(forKey: .schema, in: fields, debugDescription: "Invalid v2 frame")
        }
        switch try fields.decode(String.self, forKey: .type) {
        case "source":
            let state = try fields.decode(State.self, forKey: .state)
            guard state != .receiving || observationAge != nil else {
                throw DecodingError.dataCorruptedError(
                    forKey: .state, in: fields, debugDescription: "Unobserved source"
                )
            }
            payload = .source(state)
        case "deck":
            let deck = try Deck(from: decoder)
            guard deck.valid else {
                throw DecodingError.dataCorruptedError(forKey: .type, in: fields, debugDescription: "Invalid deck")
            }
            payload = .deck(deck)
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: fields, debugDescription: "Not live timing")
        }
    }
}

func isLowercaseHex(_ text: String, length: Int) -> Bool {
    text.utf8.count == length && text.utf8.allSatisfy { (48 ... 57).contains($0) || (97 ... 102).contains($0) }
}

/// Only a source baseline identifies a connection. Sequence gaps are normal: publication is global,
/// but the hub coalesces unsent motion independently for each deck.
struct LiveWaveformState {
    private static let maxObservationAge = 1000.0
    private static let maxTransportLag = 250.0
    private static let futureTolerance = 1.0

    private struct Stamp {
        let sequence: UInt64
        let published: Double

        init(_ frame: LiveWaveformFrame) {
            sequence = frame.sequence
            published = frame.published
        }

        func precedes(_ frame: LiveWaveformFrame) -> Bool {
            sequence < frame.sequence && published <= frame.published
        }
    }

    private struct Slot {
        let stamp: Stamp
        let generation: UInt64
        var reading: LiveWaveformFrame.Deck?
        var observation: Double?
        var resolvedTrack: String?
        var conflictingTrack = false
    }

    private var sessionId: String?
    private var source: LiveWaveformFrame.State = .unknown
    private var sourceStamp: Stamp?
    private var sourceObservation: Double?
    private var slots: [Int: Slot] = [:]
    private var heardSource = false

    mutating func disconnect() {
        let previouslyHeard = heardSource
        self = Self()
        heardSource = previouslyHeard
    }

    mutating func receive(_ frame: LiveWaveformFrame, now: Double) {
        let transportLag = now - frame.published
        guard transportLag >= -Self.futureTolerance, sessionId == nil || sessionId == frame.sessionId else { return }
        let timely = transportLag < Self.maxTransportLag
        let observation = frame.observationAge.flatMap { $0 <= frame.published ? min(now, frame.published - $0) : nil }
        switch frame.payload {
        case let .source(state):
            receiveSource(state, frame: frame, observation: timely ? observation : nil)
        case let .deck(deck):
            receiveDeck(deck, frame: frame, observation: observation, timely: timely)
        }
    }

    private mutating func receiveSource(
        _ state: LiveWaveformFrame.State, frame: LiveWaveformFrame, observation: Double?
    ) {
        guard sourceStamp?.precedes(frame) != false else { return }
        sessionId = frame.sessionId
        sourceStamp = Stamp(frame)
        source = state
        heardSource = heardSource || state != .unknown
        // A delayed baseline may identify the socket, but cannot establish fresh activity.
        sourceObservation = state == .receiving ? observation : nil
        for deck in slots.keys {
            slots[deck]?.reading = nil
            slots[deck]?.observation = nil
        }
    }

    private mutating func receiveDeck(
        _ deck: LiveWaveformFrame.Deck, frame: LiveWaveformFrame, observation: Double?, timely: Bool
    ) {
        guard source == .receiving, let sourceStamp, sourceStamp.precedes(frame) else { return }
        let previous = slots[deck.deck]
        guard previous?.stamp.precedes(frame) != false, deck.loadGeneration >= (previous?.generation ?? 0)
        else { return }
        var next = Slot(stamp: Stamp(frame), generation: deck.loadGeneration)
        if previous?.generation == next.generation {
            next.resolvedTrack = previous?.resolvedTrack
            next.conflictingTrack = previous?.conflictingTrack == true
        }
        if let track = deck.trackId {
            // Even a delayed frame can contradict earlier proof; it cannot provide position or display peaks.
            next.conflictingTrack = next.conflictingTrack || next.resolvedTrack.map { $0 != track } == true
            next.resolvedTrack = track
        }
        if timely {
            next.reading = deck
            next.observation = observation
        }
        slots[deck.deck] = next
    }

    func latest(deck: Int, now: Double) -> LiveWaveformReading {
        // Source only publishes on transitions, not on every datagram. A fresh deck observation
        // also proves the already-receiving source is still active, even on an unselected deck.
        let active = source == .receiving && (fresh(sourceObservation, now: now)
            || slots.values.contains { fresh($0.observation, now: now) })
        guard active else { return blank(deck, state: heardSource ? .stale : .unknown) }
        guard let slot = slots[deck] else { return blank(deck, state: .unknown) }
        guard let sample = slot.reading else { return blank(deck, state: .stale) }
        if sample.state == .stale || (slot.observation != nil && !fresh(slot.observation, now: now)) {
            return blank(deck, state: .stale)
        }
        guard sample.loaded == true, fresh(slot.observation, now: now) else {
            return blank(deck, state: sample.state == .unloaded ? .unloaded : .unknown)
        }
        let elapsed = sample.time.flatMap { time in sample.duration.map { time <= $0 } == false ? nil : time }
        let snapshot = WaveformSnapshot(liveDeck: deck, state: sample.state, time: elapsed,
                                        duration: sample.duration, identity: sample.identity)
        let resolvedKey = WaveformProofKey(
            deck: deck, sessionID: sessionId, generation: slot.generation,
            trackID: slot.conflictingTrack ? nil : sample.trackId
        )
        return LiveWaveformReading(snapshot: snapshot, resolvedKey: resolvedKey)
    }

    private func fresh(_ observation: Double?, now: Double) -> Bool {
        observation.map { now - $0 < Self.maxObservationAge } == true
    }

    private func blank(_ deck: Int, state: WaveformSnapshot.State) -> LiveWaveformReading {
        LiveWaveformReading(snapshot: WaveformSnapshot(liveDeck: deck, state: state))
    }
}
