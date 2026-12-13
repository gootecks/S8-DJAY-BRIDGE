import Foundation
import S8Views

struct HubFrame: Decodable {
    enum SourceState: String, Decodable { case unknown, receiving, stale }
    enum DeckState: String, Decodable { case unknown, unloaded, paused, playing, stale }
    enum PlayingSource: String, Decodable { case observed, inferred }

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

        var observedPlaying: Bool? {
            guard playingSource == .observed else { return nil }
            switch state {
            case .playing: return true
            case .paused: return false
            case .unknown, .unloaded, .stale: return nil
            }
        }

        func snapshot() -> DeckSnapshot {
            switch state {
            case .stale: return blank("Deck telemetry stale")
            case .unloaded: return blank("No track loaded")
            case .unknown: return blank("Deck state unknown")
            case .playing, .paused: break
            }
            // DeckSnapshot renders false as PAUSED when a title or artist is present.
            // A producer inference is not confirmation of either playback state.
            guard let observedPlaying else { return blank("Playback unconfirmed") }
            let safeDuration = Self.safeTime(duration).flatMap { $0 > 0 ? $0 : nil }
            let elapsed = Self.safeTime(time).flatMap { time in
                safeDuration.map { time <= $0 } == false ? nil : time
            }
            return DeckSnapshot(
                deck: deck, title: title, artist: artist, elapsed: elapsed, duration: safeDuration,
                playing: observedPlaying, notice: title == nil && artist == nil ? "Track metadata unavailable" : nil
            )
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
        case incompatible
        case ignored
    }

    private enum Keys: String, CodingKey {
        case schema, type, sessionId, sequence, publishedMonotonicMs, publishedAt, observationAgeMs, state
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
            let deck = try Deck(from: decoder)
            guard deck.valid else {
                throw DecodingError.dataCorruptedError(forKey: .type, in: fields, debugDescription: "Invalid deck")
            }
            payload = try .deck(deck, Self.decodeTiming(fields))
        default:
            payload = .ignored
        }
    }

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }

    private static func decodeTiming(_ fields: KeyedDecodingContainer<Keys>) throws -> Timing {
        let sessionId = try fields.decode(String.self, forKey: .sessionId)
        let sequence = try fields.decode(UInt64.self, forKey: .sequence)
        let published = try fields.decode(Double.self, forKey: .publishedMonotonicMs)
        let wallTime = try fields.decode(Double.self, forKey: .publishedAt)
        let age = try fields.decode(Double?.self, forKey: .observationAgeMs)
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
