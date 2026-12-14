@testable import DJRig
import Foundation
import S8Views
import XCTest

@MainActor
final class RigWaveformsTests: XCTestCase {
    func testIdentityLossAndMalformedEvidencePreserveCurrentTiming() throws {
        let replay = Replay()
        try replay.receive(rigSource(1, at: 5000), at: 5000)
        try replay.receive(Self.resolved(2, at: 5010), at: 5010)
        try assertPresentation(replay, at: 5010, trackID: "original", generation: 1)

        let loss: [[String: Any]] = [
            [:], ["identity": "ambiguous"], ["identity": "ambiguous", "track_id": "original"],
            ["identity": "resolved"], ["identity": "resolved", "track_id": " "],
            ["identity": "resolved", "track_id": 19], ["identity": 2, "track_id": "original"],
            ["track_id": "original"]
        ]
        for (offset, overrides) in loss.enumerated() {
            let now = 5020 + Double(offset) * 10
            let elapsed = Double(offset + 20)
            try replay.receive(rigDeck(UInt64(offset + 3), at: now, elapsed: elapsed, with: overrides), at: now)
            let readout = try assertPresentation(replay, at: now)
            XCTAssertEqual(readout.decks[3]?.elapsed, elapsed)
        }

        try replay.receive(Self.resolved(11, at: 5110), at: 5110)
        try assertPresentation(replay, at: 5110, trackID: "original", generation: 1)
    }

    func testDelayedContradictionCannotRestoreEitherIdentityInSameGeneration() throws {
        let replay = Replay()
        try replay.receive(rigSource(1, at: 5000), at: 5000)
        try replay.receive(Self.resolved(2, at: 5010), at: 5010)
        try assertPresentation(replay, at: 5010, trackID: "original", generation: 1)

        try replay.receive(Self.resolved(3, at: 5020, trackID: "conflict"), at: 5300)
        XCTAssertNil(replay.read(at: 5300).decks[3]?.elapsed)
        try replay.receive(Self.resolved(4, at: 5310), at: 5310)
        try assertPresentation(replay, at: 5310)
        try replay.receive(Self.resolved(5, at: 5320, trackID: "conflict"), at: 5320)
        XCTAssertEqual(try assertPresentation(replay, at: 5320).decks[3]?.elapsed, 7)

        try replay.receive(rigSource(6, at: 5330), at: 5330)
        try replay.receive(Self.resolved(7, at: 5340), at: 5340)
        try assertPresentation(replay, at: 5340)
        try replay.receive(rigDeck(8, at: 5350, with: ["load_generation": 2, "identity": "ambiguous"]), at: 5350)
        try replay.receive(Self.resolved(9, at: 5360), at: 5360)
        XCTAssertEqual(try assertPresentation(replay, at: 5360).deckReadings[3]?.loadGeneration, 2)
        try replay.receive(Self.resolved(10, at: 5370, generation: 2, trackID: "replacement"), at: 5370)
        try assertPresentation(replay, at: 5370, trackID: "replacement", generation: 2)
    }

    func testStaleDeckRevokesOnlyItsOwnProofAndEjectBlocksPreviousLoad() throws {
        let replay = Replay()
        try replay.receive(rigSource(1, at: 5000), at: 5000)
        try replay.receive(Self.resolved(2, at: 5010), at: 5010)
        try assertPresentation(replay, at: 5010, trackID: "original", generation: 1)

        try replay.receive(Self.resolved(3, at: 6010, deck: 4), at: 6010)
        let stale = try assertPresentation(replay, at: 6010)
        XCTAssertEqual(stale.health, "Live")
        XCTAssertNil(stale.decks[3]?.elapsed)
        try assertPresentation(replay, at: 6010, deck: 4, trackID: "original", generation: 1)

        try replay.receive(rigDeck(4, at: 6020, with: ["state": "unloaded", "loaded": false]), at: 6020)
        try replay.receive(Self.resolved(5, at: 6030), at: 6030)
        XCTAssertNil(try assertPresentation(replay, at: 6030).decks[3]?.elapsed)
        try assertPresentation(replay, at: 6030, deck: 4, trackID: "original", generation: 1)
    }

    func testReconnectRequiresFreshEvidenceAndUsesNewSessionKey() throws {
        let replay = Replay()
        try replay.receive(rigSource(1, at: 5000), at: 5000)
        try replay.receive(Self.resolved(2, at: 5010), at: 5010)
        try assertPresentation(replay, at: 5010, trackID: "original", generation: 1)
        let previous = replay.waveforms.input(for: 3)

        replay.reconnect(RigFeedState())
        try assertPresentation(replay, at: 5020)
        replay.reconnect(RigFeedState(phase: .open, requestedAt: 5030, openedAt: 5040))
        try replay.receive(rigSource(1, at: 5040, session: otherRigSession), at: 5040)
        try replay.receive(Self.resolved(3, at: 5050), at: 5050)
        try assertPresentation(replay, at: 5050)
        try replay.receive(Self.resolved(2, at: 5060, session: otherRigSession), at: 5060)
        try assertPresentation(replay, at: 5060, trackID: "original", generation: 1, session: otherRigSession)
        XCTAssertNotEqual(replay.waveforms.input(for: 3), previous)
    }

    func testZoomChangesOnlySelectedDeckAndRetainsItsValueAcrossSamples() throws {
        let replay = Replay()
        try replay.receive(rigSource(1, at: 5000), at: 5000)
        try replay.receive(Self.resolved(2, at: 5010), at: 5010)
        try replay.receive(Self.resolved(3, at: 5020, deck: 4), at: 5020)
        try assertPresentation(replay, at: 5020, trackID: "original", generation: 1)
        let right = replay.waveforms.input(for: 4)

        replay.waveforms.adjustZoom(4, deck: 3)
        try assertPresentation(replay, at: 5020, trackID: "original", generation: 1, zoom: 4)
        XCTAssertEqual(replay.waveforms.input(for: 4), right)
        replay.waveforms.adjustZoom(Int.max, deck: 3)
        try assertPresentation(replay, at: 5020, trackID: "original", generation: 1, zoom: 0.25)
        replay.waveforms.adjustZoom(Int.min, deck: 3)
        try assertPresentation(replay, at: 5020, trackID: "original", generation: 1, zoom: 120)
    }

    @discardableResult
    private func assertPresentation(
        _ replay: Replay, at now: Double, deck: Int = 3, trackID: String? = nil, generation: UInt64? = nil,
        session: String = rigSession, zoom: Double = 8, file: StaticString = #filePath, line: UInt = #line
    ) throws -> RigReadout {
        let readout = replay.read(at: now)
        let snapshot = try XCTUnwrap(readout.decks[deck], file: file, line: line)
        let expected = RigWaveformPresentation(
            deck: snapshot, sessionID: trackID == nil ? nil : session, generation: generation,
            trackID: trackID, cache: nil, zoom: zoom
        )
        XCTAssertEqual(readout.deckReadings[deck]?.trackID, trackID, file: file, line: line)
        XCTAssertEqual(replay.waveforms.input(for: deck), expected, file: file, line: line)
        return readout
    }

    private static func resolved(
        _ sequence: UInt64, at now: Double, deck: Int = 3, generation: UInt64 = 1,
        trackID: String = "original", session: String = rigSession
    ) -> [String: Any] {
        rigDeck(sequence, at: now, deck: deck, with: [
            "identity": "resolved", "track_id": trackID, "load_generation": generation, "session_id": session
        ])
    }

    @MainActor
    private final class Replay {
        let waveforms = RigWaveforms(cache: nil)
        private let feed = Feed()
        private lazy var session = RigSession(feed: feed)
        private let decoder = HubFrame.makeDecoder()

        func reconnect(_ state: RigFeedState) {
            feed.state = state
        }

        func receive(_ payload: [String: Any], at now: Double) throws {
            let data = try JSONSerialization.data(withJSONObject: payload)
            try feed.state.receive(decoder.decode(HubFrame.self, from: data), at: now)
        }

        func read(at now: Double) -> RigReadout {
            feed.now = now
            session.start()
            let readout = session.sample(running: true, selection: RigSelection(left: 3, right: 4))
            waveforms.observe(readout)
            return readout
        }
    }

    @MainActor
    private final class Feed: RigFeeding {
        var state = RigFeedState(phase: .open)
        var now = 0.0

        func start() {}
        func stop() {}
        func snapshot() -> RigReadout {
            state.snapshot(at: now)
        }
    }
}
