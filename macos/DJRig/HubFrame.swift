import Foundation
import S8Views

struct HubFrame: Decodable {
    enum SourceState: String, Decodable { case unknown, receiving, stale }
    enum DeckState: String, Decodable { case unknown, unloaded, paused, playing, stale }
    enum PlayingSource: String, Decodable { case observed, inferred }

    struct LastSong: Decodable {
        let title: String?
        let artist: String?
        let duration: Double?
        let trackId: String?
        let ageMs: Double
    }

    struct Deck: Decodable {
        let deck: Int
        let state: DeckState
        let loadGeneration: UInt64
        let loaded: Bool?
        let playing: Bool?
        let playingSource: PlayingSource?
        let title: String?
        let artist: String?
        let time: Double?
        let duration: Double?
        let loopActive: Bool?
        var resolvedTrackID: String?
        var coach: DeckCoach?
        var lastSong: LastSong?
        var transition: Transition?
        var phraseLock: [PhrasePair]?

        var valid: Bool {
            guard (1 ... 4).contains(deck) else { return false }
            switch state {
            case .playing: return loaded == true && playing == true
            case .paused: return loaded == true && playing == false
            case .unloaded: return loaded == false
            case .stale: return loaded == nil
            case .unknown: return true
            }
        }

        var hasLoadedTrack: Bool {
            state == .playing || state == .paused
        }

        /// Play state djaykit reports, observed or inferred from position motion. djay 6.0.2 sends
        /// `playback/playing` only as 0 on load or eject, so a deck that has played is always inferred.
        var transportPlaying: Bool? {
            guard playingSource != nil else { return nil }
            switch state {
            case .playing: return true
            case .paused: return false
            case .unknown, .unloaded, .stale: return nil
            }
        }

        var observedPlaying: Bool? {
            guard playingSource == .observed else { return nil }
            switch state {
            case .playing: return true
            case .paused: return false
            case .unknown, .unloaded, .stale: return nil
            }
        }

        var displayTitle: String? {
            title.map(Self.displayText).flatMap(Self.visible)
        }

        /// Historical display text only, never a substitute for the current frame's evidence.
        var lastKnownTitle: String? {
            lastSong?.title.map(Self.displayText).flatMap(Self.visible)
        }

        func snapshot() -> DeckSnapshot {
            switch state {
            case .stale: return blank("Deck telemetry stale")
            case .unloaded: return blank("No track loaded")
            case .unknown: return blank("Deck state unknown")
            case .playing, .paused: break
            }
            let safeDuration = Self.safeTime(duration).flatMap { $0 > 0 ? $0 : nil }
            let elapsed = Self.safeTime(time).flatMap { time in
                safeDuration.map { time <= $0 } == false ? nil : time
            }
            // Only this frame's own fields are shown; a missing field is never filled from an earlier frame.
            let shownTitle = displayTitle
            let shownArtist = artist.map(Self.displayText).flatMap(Self.visible)
            let notice: String? = switch (shownTitle, shownArtist) {
            case (nil, nil): "Track metadata unavailable"
            case (nil, _): "Track title unavailable"
            default: nil
            }
            return DeckSnapshot(
                deck: deck, title: shownTitle, artist: shownArtist,
                elapsed: elapsed, duration: safeDuration,
                playing: state == .playing, playbackInferred: playingSource != .observed,
                notice: notice, loopActive: loopActive, coach: coach
            )
        }

        private static func visible(_ text: String) -> String? {
            text.allSatisfy(\.isWhitespace) ? nil : text
        }

        /// Older external receivers can still send Latin-1 octal escapes. Never infer an ID here.
        private static func displayText(_ text: String) -> String {
            guard text.utf8.contains(0x5C) else { return text }
            var rest = text[...]
            var result = ""
            while let slash = rest.firstIndex(of: "\\") {
                result += rest[..<slash]
                rest = rest[rest.index(after: slash)...]
                let suffix = rest.dropFirst(3)
                if let byte = UInt8(rest.prefix(3), radix: 8), byte >= 0xC0, suffix.first?.isNumber != true {
                    result.unicodeScalars.append(UnicodeScalar(byte))
                    rest = suffix
                } else {
                    result.append("\\")
                }
            }
            result += rest
            return result
        }

        private func blank(_ notice: String) -> DeckSnapshot {
            DeckSnapshot(deck: deck, notice: notice)
        }

        private static func safeTime(_ value: Double?) -> Double? {
            // DeckTime formats seconds by converting to Int. Double(Int.max) rounds up on arm64.
            guard let value, value.isFinite, value >= 0, value < Double(Int.max) else { return nil }
            return value
        }
    }

    struct Timing {
        let sessionId: String
        let sequence: UInt64
        let published: Double
        let observationAge: Double?

        func observation(at now: Double) -> Double? {
            observationAge.flatMap { age in age <= published ? min(now, published - age) : nil }
        }
    }

    enum Payload {
        case source(SourceState, Timing)
        case deck(Deck, Timing)
        case tagAck(requestID: String, tagID: UInt64, Timing)
        case incompatible
        case ignored
    }

    private enum Keys: String, CodingKey {
        case schema, type, sessionId, sequence, publishedMonotonicMs, publishedAt, observationAgeMs, state
        case identity, trackId, requestId, tagId, coach, lastSong, transition, phraseLock
        case taggedAt = "at"
    }

    let payload: Payload

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: Keys.self)
        guard try fields.decode(String.self, forKey: .schema) == "deck-state/2" else {
            payload = .incompatible
            return
        }
        switch try fields.decode(String.self, forKey: .type) {
        case "source":
            let state = try fields.decode(SourceState.self, forKey: .state)
            let timing = try Self.decodeTiming(fields)
            guard state != .receiving || timing.observationAge != nil else {
                throw DecodingError.dataCorruptedError(
                    forKey: .state,
                    in: fields,
                    debugDescription: "Unobserved source"
                )
            }
            payload = .source(state, timing)
        case "deck":
            var deck = try Deck(from: decoder)
            guard deck.valid else {
                throw DecodingError.dataCorruptedError(forKey: .type, in: fields, debugDescription: "Invalid deck")
            }
            // Identity is optional evidence. Invalid or unknown values revoke proof without losing real timing.
            let hasResolvedIdentity =
                deck.hasLoadedTrack && (try? fields.decode(String.self, forKey: .identity)) == "resolved"
            if hasResolvedIdentity, let track = try? fields.decode(String.self, forKey: .trackId) {
                deck.resolvedTrackID = track.allSatisfy(\.isWhitespace) ? nil : track
            }
            // An absent or incompatible extension must not drop the base deck frame.
            deck.coach = deck.hasLoadedTrack ? try? fields.decode(DeckCoach.self, forKey: .coach) : nil
            deck.lastSong = deck.state == .stale ? try? fields.decode(LastSong.self, forKey: .lastSong) : nil
            deck.transition = try? fields.decode(Deck.Transition.self, forKey: .transition)
            if deck.state == .playing, let pairs = try? fields.decode([PhrasePair].self, forKey: .phraseLock) {
                deck.phraseLock = PhrasePair.usable(pairs)
            }
            payload = try .deck(deck, Self.decodeTiming(fields))
        case "tag_ack":
            let requestID = try fields.decode(String.self, forKey: .requestId)
            let tagID = try fields.decode(UInt64.self, forKey: .tagId)
            let taggedAt = try fields.decode(Double.self, forKey: .taggedAt)
            guard !requestID.isEmpty, requestID.utf8.count <= 128, tagID > 0, taggedAt.isFinite else {
                throw DecodingError.dataCorruptedError(forKey: .type, in: fields, debugDescription: "Invalid tag ACK")
            }
            payload = try .tagAck(requestID: requestID, tagID: tagID, Self.decodeTiming(fields, hasObservation: false))
        default:
            payload = .ignored
        }
    }

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }

    private static func decodeTiming(
        _ fields: KeyedDecodingContainer<Keys>, hasObservation: Bool = true
    ) throws -> Timing {
        let sessionId = try fields.decode(String.self, forKey: .sessionId)
        let sequence = try fields.decode(UInt64.self, forKey: .sequence)
        let published = try fields.decode(Double.self, forKey: .publishedMonotonicMs)
        let wallTime = try fields.decode(Double.self, forKey: .publishedAt)
        let age = try hasObservation ? fields.decode(Double?.self, forKey: .observationAgeMs) : nil
        let hex = sessionId.utf8
        guard hex.count == 32, hex.allSatisfy({ (48 ... 57).contains($0) || (97 ... 102).contains($0) }),
              sequence > 0, published.isFinite, published >= 0, wallTime.isFinite,
              age.map({ $0.isFinite && $0 >= 0 }) != false
        else {
            throw DecodingError.dataCorruptedError(forKey: .schema, in: fields, debugDescription: "Invalid timing")
        }
        return Timing(sessionId: sessionId, sequence: sequence, published: published, observationAge: age)
    }
}

extension HubFrame.Deck {
    private enum CodingKeys: String, CodingKey {
        case deck, state, loadGeneration, loaded, playing, playingSource, title, artist, time, duration, loopActive
    }
}
