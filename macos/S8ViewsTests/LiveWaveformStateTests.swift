@testable import S8Views
import XCTest

final class LiveWaveformStateTests: XCTestCase {
    func testMotionHoldsPausedSamplesAndSnapsToSeekAndWrap() throws {
        var receiver = LiveWaveformState()
        try deliver(source(1, at: 1000), to: &receiver)
        try deliver(deck(2, at: 1010, time: 3), to: &receiver)
        try deliver(deck(3, at: 1050, time: 3.08), to: &receiver)
        XCTAssertEqual(receiver.latest(deck: 3, now: 1060).snapshot.elapsed, 3.08)
        try deliver(deck(4, at: 1080, time: 3.08, state: "paused", transition: "playback"), to: &receiver)
        let paused = receiver.latest(deck: 3, now: 1400)
        XCTAssertEqual(paused.snapshot.state, .paused)
        XCTAssertEqual(paused.snapshot.elapsed, 3.08)
        try deliver(deck(5, at: 1450, time: 11.5, state: "paused", transition: "seek"), to: &receiver)
        XCTAssertEqual(receiver.latest(deck: 3, now: 1460).snapshot.viewport(seconds: 4), 9.5 ..< 13.5)
        try deliver(deck(6, at: 1500, time: 11.99, transition: "loop"), to: &receiver)
        try deliver(deck(7, at: 1520, time: 9.02, transition: "wrap"), to: &receiver)
        let wrapped = receiver.latest(deck: 3, now: 1530).snapshot
        XCTAssertEqual(wrapped.state, .playing)
        XCTAssertEqual(wrapped.elapsed, 9.02)
        XCTAssertEqual(wrapped.progress, 9.02 / 16)
    }

    func testSilenceAndOneDeckDropExpireByObservationNotArrival() throws {
        var receiver = LiveWaveformState()
        try deliver(source(1, at: 1000), to: &receiver)
        try deliver(deck(2, at: 1010, number: 4, time: 5), to: &receiver)
        try deliver(deck(3, at: 1900, number: 4, time: 5, observationAge: 890), to: &receiver)
        XCTAssertEqual(receiver.latest(deck: 4, now: 2009).snapshot.elapsed, 5)
        try deliver(deck(4, at: 2010, number: 3, time: 4), to: &receiver)
        let silentD = receiver.latest(deck: 4, now: 2010)
        XCTAssertEqual(silentD.snapshot.state, .stale)
        XCTAssertNil(silentD.proofKey)
        XCTAssertEqual(receiver.latest(deck: 3, now: 2010).snapshot.elapsed, 4)
        let silence = receiver.latest(deck: 3, now: 3010)
        XCTAssertEqual(silence.snapshot.state, .stale)
        XCTAssertNil(silence.snapshot.elapsed)
        XCTAssertNil(silence.proofKey)

        try deliver(source(5, at: 3100, state: "stale", age: 1090), to: &receiver)
        try deliver(deck(6, at: 3110, time: 9), to: &receiver)
        XCTAssertNil(receiver.latest(deck: 3, now: 3110).snapshot.elapsed)
        try deliver(source(7, at: 3120), to: &receiver)
        XCTAssertNil(receiver.latest(deck: 3, now: 3120).snapshot.elapsed)
        try deliver(deck(8, at: 3130, time: 10, transition: "recovered"), to: &receiver)
        XCTAssertEqual(receiver.latest(deck: 3, now: 3130).snapshot.elapsed, 10)
    }

    func testTransportLagAndSourceOrDeckOrderCannotReplayOldSamples() throws {
        var receiver = LiveWaveformState()
        try deliver(deck(1, at: 1000, time: 2), to: &receiver)
        XCTAssertNil(receiver.latest(deck: 3, now: 1000).snapshot.elapsed)
        try deliver(source(2, at: 1010), to: &receiver, now: 1600)
        try deliver(deck(3, at: 1020, time: 4), to: &receiver, now: 1600)
        XCTAssertNil(
            receiver.latest(deck: 3, now: 1600).snapshot.elapsed, "Age zero at publication is not fresh on receipt"
        )
        try deliver(deck(4, at: 1595, time: 6, observationAge: 998), to: &receiver, now: 1600)
        XCTAssertNil(receiver.latest(deck: 3, now: 1600).snapshot.elapsed, "Observation age includes TCP transit")
        try deliver(deck(5, at: 1610, time: 8), to: &receiver)
        try deliver(deck(5, at: 1620, time: 7), to: &receiver)
        try deliver(deck(6, at: 1600, time: 7), to: &receiver, now: 1620)
        try deliver(deck(7, at: 1800, time: 7), to: &receiver, now: 1620)
        try deliver(deck(8, at: 1620, time: 7, session: otherSession), to: &receiver)
        try deliver(source(9, at: 1620, state: "stale", session: otherSession), to: &receiver)
        try deliver(source(2, at: 1620, state: "stale"), to: &receiver)
        try deliver(deck(9, at: 1620, number: 4, time: 5), to: &receiver)
        XCTAssertEqual(receiver.latest(deck: 3, now: 1620).snapshot.elapsed, 8)
        XCTAssertEqual(receiver.latest(deck: 4, now: 1620).snapshot.elapsed, 5)

        receiver.disconnect()
        XCTAssertEqual(receiver.latest(deck: 3, now: 1625).snapshot.state, .stale)
        try deliver(source(1, at: 1630, session: otherSession), to: &receiver)
        try deliver(deck(2, at: 1640, time: 1, session: otherSession), to: &receiver)
        XCTAssertEqual(receiver.latest(deck: 3, now: 1640).snapshot.elapsed, 1)
        XCTAssertNil(receiver.latest(deck: 4, now: 1640).snapshot.elapsed)
    }

    func testProofWaitsForFreshKnownPositionAndDuration() throws {
        var receiver = LiveWaveformState()
        try deliver(source(1, at: 100), to: &receiver)
        struct Sample {
            let sequence: UInt64
            let elapsed: Double
            let duration: Double?
            let age: Double
        }
        let samples = [
            Sample(sequence: 2, elapsed: 3, duration: 16, age: 201),
            Sample(sequence: 3, elapsed: 17, duration: 16, age: 0),
            Sample(sequence: 4, elapsed: 3, duration: nil, age: 0)
        ]
        for sample in samples {
            var frame = deck(sample.sequence, at: 200, time: sample.elapsed, observationAge: sample.age)
            frame["duration"] = sample.duration.map { $0 as Any } ?? NSNull()
            try deliver(frame, to: &receiver)
            XCTAssertNil(receiver.latest(deck: 3, now: 200).proofKey)
        }
        try deliver(deck(5, at: 200, time: 16), to: &receiver)
        XCTAssertNotNil(receiver.latest(deck: 3, now: 200).proofKey)
        XCTAssertNil(receiver.latest(deck: 3, now: 1200).proofKey)
    }

    func testBackloggedIdentityChangeRevokesProofWithoutRestoringOldTiming() throws {
        var receiver = LiveWaveformState()
        try deliver(source(1, at: 1000), to: &receiver)
        try deliver(deck(2, at: 1010, time: 2), to: &receiver)
        XCTAssertNotNil(receiver.latest(deck: 3, now: 1010).proofKey)

        try deliver(deck(3, at: 1100, time: 3, track: "other-track"), to: &receiver, now: 1550)
        XCTAssertNil(receiver.latest(deck: 3, now: 1550).snapshot.elapsed)
        try deliver(deck(4, at: 1560, time: 4), to: &receiver)
        XCTAssertEqual(receiver.latest(deck: 3, now: 1560).snapshot.elapsed, 4)
        XCTAssertNil(receiver.latest(deck: 3, now: 1560).proofKey)
    }

    func testLoadAndIdentityReplacementNeverCarryTheOldProof() throws {
        var receiver = LiveWaveformState()
        try deliver(source(1, at: 1000), to: &receiver)
        try deliver(deck(2, at: 1010, time: 9), to: &receiver)
        let original = receiver.latest(deck: 3, now: 1010)
        XCTAssertEqual(original.proofKey?.trackId, "synthetic-track")
        try deliver(deck(3, at: 1020, time: nil, transition: "load", track: nil, generation: 8), to: &receiver)
        XCTAssertNil(receiver.latest(deck: 3, now: 1020).proofKey)
        XCTAssertNil(receiver.latest(deck: 3, now: 1020).snapshot.elapsed)
        try deliver(deck(4, at: 1030, time: 9), to: &receiver)
        XCTAssertNil(receiver.latest(deck: 3, now: 1030).snapshot.elapsed, "Earlier generations cannot return")
        try deliver(deck(5, at: 1040, time: 1, track: nil, generation: 8), to: &receiver)
        XCTAssertEqual(receiver.latest(deck: 3, now: 1040).snapshot.elapsed, 1)
        XCTAssertNil(receiver.latest(deck: 3, now: 1040).proofKey)
        try deliver(deck(6, at: 1050, time: 2, generation: 8), to: &receiver)
        XCTAssertEqual(receiver.latest(deck: 3, now: 1050).proofKey?.load.loadGeneration, 8)
        try deliver(deck(7, at: 1060, time: 3, track: "contradiction", generation: 8), to: &receiver)
        try deliver(deck(8, at: 1070, time: 4, generation: 8), to: &receiver)
        XCTAssertEqual(receiver.latest(deck: 3, now: 1070).snapshot.elapsed, 4)
        XCTAssertNil(receiver.latest(deck: 3, now: 1070).proofKey)
        try deliver(deck(9, at: 1080, time: nil, state: "unloaded", transition: "eject", track: nil, generation: 8),
                    to: &receiver)
        XCTAssertEqual(receiver.latest(deck: 3, now: 1080).snapshot.state, .unloaded)
    }
}

let testSession = "00000000000000000000000000000001"
let otherSession = "00000000000000000000000000000002"

func source(
    _ sequence: UInt64, at published: Double, state: String = "receiving", age: Double? = 0,
    session: String = testSession
) -> [String: Any] {
    var frame = wire(sequence, at: published, type: "source", session: session, age: age)
    frame["state"] = state
    return frame
}

func deck(
    _ sequence: UInt64, at published: Double, number: Int = 3, time: Double?, state: String = "playing",
    transition: String = "motion", observationAge: Double? = 0, track: String? = "synthetic-track",
    generation: UInt64 = 7, session: String = testSession
) -> [String: Any] {
    let payload: [String: Any] = [
        "deck": number, "transition": transition, "state": state, "load_generation": generation,
        "change_age_ms": 0, "loaded": state != "unloaded", "time": json(time), "phase": NSNull(),
        "playing": state == "playing", "playing_source": "observed", "title": "Synthetic fixture", "artist": NSNull(),
        "duration": 16, "identity": track == nil ? "unmatched" : "resolved", "track_id": json(track),
        "loop_active": transition == "loop" || transition == "wrap", "loop_in": 9, "loop_out": 12
    ]
    return wire(sequence, at: published, type: "deck", session: session, age: observationAge)
        .merging(payload) { _, new in new }
}

private func json(_ optional: (some Any)?) -> Any {
    (optional as Any?) ?? NSNull()
}

private func wire(
    _ sequence: UInt64, at published: Double, type: String, session: String, age: Double?
) -> [String: Any] {
    [
        "schema": "deck-state/2", "type": type, "session_id": session, "sequence": sequence,
        "published_monotonic_ms": published, "published_at": 1_700_000_000, "observation_age_ms": json(age)
    ]
}

func deliver(_ object: [String: Any], to state: inout LiveWaveformState, now: Double? = nil) throws {
    let bytes = try JSONSerialization.data(withJSONObject: object)
    let frame = try waveformDecoder().decode(LiveWaveformFrame.self, from: bytes)
    state.receive(frame, now: now ?? frame.published)
}
