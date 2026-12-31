/// Queue-owned, private diagnostics. Retains at most one session and four deck slots.
struct RigFeedDiagnostics {
    enum Connection: String, Sendable {
        case upgraded, unavailable, incompatible, disconnected, stopped
        case upgradeFailed = "upgrade_failed"
    }

    enum AgeBand: String, Sendable {
        case missing
        case under250 = "lt250ms"
        case under1000 = "250to999ms"
        case expired = "ge1000ms"

        init(_ age: Double?) {
            guard let age else {
                self = .missing
                return
            }
            self = if age < 250 {
                .under250
            } else if age < RigFeedState.maxObservationAge {
                .under1000
            } else {
                .expired
            }
        }
    }

    enum Evidence: String, Sendable {
        case unavailable, unknown, stale, verified
    }

    struct Projection: Equatable, Sendable {
        let snapshot: Evidence
        let freshReading: Evidence
        let age: AgeBand
    }

    enum Event: Equatable, Sendable {
        case connection(Connection, session: UInt64?)
        case firstSource(
            session: UInt64, sequence: UInt64, state: HubFrame.SourceState, transport: AgeBand, age: AgeBand
        )
        case firstDeck(
            session: UInt64, deck: Int, sequence: UInt64, state: HubFrame.DeckState, transport: AgeBand, age: AgeBand
        )
        case deckReadout(session: UInt64, deck: Int, sequence: UInt64?, projection: Projection)

        var line: String {
            switch self {
            case let .connection(outcome, session):
                "deck-feed-connection outcome=\(outcome.rawValue) session=\(session.map(String.init) ?? "none")"
            case let .firstSource(session, sequence, state, transport, age):
                "deck-feed-first-source schema=deck-state/2 session=\(session) seq=\(sequence) state=\(state.rawValue)"
                    + " transport=\(transport.rawValue) age=\(age.rawValue)"
            case let .firstDeck(session, deck, sequence, state, transport, age):
                "deck-feed-first-deck session=\(session) deck=\(deck) seq=\(sequence) state=\(state.rawValue)"
                    + " transport=\(transport.rawValue) age=\(age.rawValue)"
            case let .deckReadout(session, deck, sequence, value):
                "deck-feed-readout session=\(session) deck=\(deck) seq=\(sequence.map(String.init) ?? "none")"
                    + " snapshot=\(value.snapshot.rawValue) fresh_reading=\(value.freshReading.rawValue)"
                    + " age=\(value.age.rawValue)"
            }
        }
    }

    private struct Slot {
        var sequence: UInt64?
        var lastProjection: Projection?
        var lastSampleAt: Double?
    }

    private static let minimumSampleInterval = 1000.0

    private let record: (Event) -> Void
    private var lastConnection: Connection?
    private var sessionID: String?
    private var receivedSource = false
    private var ordinal: UInt64 = 0
    private var slots: [Int: Slot] = [:]

    init(record: @escaping (Event) -> Void) {
        self.record = record
    }

    mutating func connection(_ outcome: Connection) {
        guard outcome != lastConnection else { return }
        lastConnection = outcome
        record(.connection(outcome, session: receivedSource ? ordinal : nil))
        if outcome != .incompatible {
            receivedSource = false
            slots.removeAll(keepingCapacity: true)
        }
    }

    mutating func accepted(_ frame: HubFrame, at now: Double) {
        switch frame.payload {
        case let .source(state, timing) where !receivedSource || sessionID != timing.sessionId:
            // Keep the same local ordinal when the publisher survives a reconnect.
            if sessionID != timing.sessionId {
                sessionID = timing.sessionId
                ordinal += 1
            }
            receivedSource = true
            slots.removeAll(keepingCapacity: true)
            record(.firstSource(
                session: ordinal, sequence: timing.sequence, state: state,
                transport: AgeBand(now - timing.published), age: Self.observationBand(timing, at: now)
            ))
        case let .deck(deck, timing):
            var slot = slots[deck.deck] ?? Slot()
            let first = slot.sequence == nil
            slot.sequence = timing.sequence
            slots[deck.deck] = slot
            if first {
                record(.firstDeck(
                    session: ordinal, deck: deck.deck, sequence: timing.sequence, state: deck.state,
                    transport: AgeBand(now - timing.published), age: Self.observationBand(timing, at: now)
                ))
            }
        default: break
        }
    }

    mutating func sample(_ readout: RigReadout, at now: Double) {
        guard receivedSource else { return }
        for deck in 1 ... 4 {
            var slot = slots[deck] ?? Slot()
            if let last = slot.lastSampleAt, now - last < Self.minimumSampleInterval {
                continue
            }
            let fresh = readout.freshReading(deck)
            let evidence: Evidence = if let fresh {
                fresh.loadUnknown ? .unknown : .verified
            } else {
                .unavailable
            }
            let projection = Projection(
                snapshot: Self.snapshotEvidence(deck, in: readout), freshReading: evidence,
                age: AgeBand(readout.deckReadings[deck]?.observationAgeMilliseconds)
            )
            guard slot.lastProjection != projection else { continue }
            slot.lastProjection = projection
            slot.lastSampleAt = now
            slots[deck] = slot
            record(.deckReadout(session: ordinal, deck: deck, sequence: slot.sequence, projection: projection))
        }
    }

    private static func observationBand(_ timing: HubFrame.Timing, at now: Double) -> AgeBand {
        AgeBand(timing.observation(at: now).map { now - $0 })
    }

    private static func snapshotEvidence(_ deck: Int, in readout: RigReadout) -> Evidence {
        guard let snapshot = readout.decks[deck] else { return .unavailable }
        switch snapshot.notice {
        case "Deck telemetry stale": return .stale
        // Fresh state can be verified without a loaded track or title. Never inspect metadata itself.
        case nil, "No track loaded", "Track metadata unavailable", "Track title unavailable": return .verified
        default: return .unknown
        }
    }
}
