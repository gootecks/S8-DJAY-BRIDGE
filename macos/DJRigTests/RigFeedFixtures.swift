import Foundation

let rigSession = "00000000000000000000000000000001"
let otherRigSession = "00000000000000000000000000000002"

func rigSource(
    _ sequence: UInt64, at published: Double, state: String = "receiving", session: String = rigSession
) -> [String: Any] {
    rigHeader(sequence, at: published, type: "source", session: session, age: 0)
        .merging(["state": state]) { _, value in value }
}

func rigDeck(
    _ sequence: UInt64, at published: Double, deck: Int = 3, elapsed: Double = 7, with overrides: [String: Any] = [:]
) -> [String: Any] {
    let fields: [String: Any] = [
        "deck": deck, "state": "playing", "load_generation": 1, "loaded": true, "playing": true,
        "playing_source": "observed", "title": "Fixture", "artist": "Artist", "time": elapsed, "duration": 300
    ]
    return rigHeader(sequence, at: published, type: "deck", session: rigSession, age: 0)
        .merging(fields) { _, value in value }
        .merging(overrides) { _, value in value }
}

private func rigHeader(
    _ sequence: UInt64, at published: Double, type: String, session: String, age: Double
) -> [String: Any] {
    [
        "schema": "deck-state/2", "type": type, "session_id": session, "sequence": sequence,
        "published_monotonic_ms": published, "published_at": 1_700_000_000, "observation_age_ms": age
    ]
}
