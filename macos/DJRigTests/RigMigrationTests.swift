@testable import DJRig
import Foundation
import XCTest

final class RigMigrationTests: XCTestCase {
    func testCaptureCClockUsesObservedStartAndFirstMotion() throws {
        var replay = try MigrationReplay(start: 0)
        // Capture C: deck B's -03:06 label held at the start of a 186.70 s track (#81).
        try replay.observe(2, elapsed: 0, at: 0, overrides: ["duration": 186.70])
        let start = replay.state.snapshot(at: 250).decks[2]
        XCTAssertEqual(start?.elapsed, 0)
        XCTAssertEqual(start?.playing, false)

        // Capture C: 8.758 s is first AX evidence, not the instant of the play press (#87).
        // Replay a synthetic play observation and a separate position observation on that clock.
        let firstEvidence = 8758.0
        try replay.observe(1, elapsed: 27.5, at: 8258)
        try replay.observe(1, elapsed: 27.5, playing: true, at: firstEvidence)
        let started = replay.state.snapshot(at: firstEvidence).decks[1]
        XCTAssertEqual(started?.playing, true)
        XCTAssertEqual(started?.elapsed, 27.5)
        XCTAssertEqual(replay.state.snapshot(at: 8808).decks[1]?.elapsed, 27.5, "Do not invent motion")

        try replay.observe(1, elapsed: 27.6, playing: true, at: 8858)
        // Read at the one-poll deadline (9.008 s), before any of the recorded AX replay phases moved
        // (9.1–9.3 s). Check for actual movement, not just the PLAYING flag.
        XCTAssertEqual(replay.state.snapshot(at: firstEvidence + 250).decks[1]?.elapsed, 27.6)
    }

    func testCaptureCPauseAndResumeWithAnInsertedSeek() throws {
        var replay = try MigrationReplay(start: 20480)
        // Capture C: 21.414 s pause and 40.003 s first resume evidence. Fractional positions,
        // pause refreshes and the seek on the held deck are synthetic, not AX label conversions.
        try replay.observe(1, elapsed: 39, playing: true, at: 21252)
        let beforePause = try XCTUnwrap(replay.state.snapshot(at: 21252).decks[1]?.elapsed)
        try replay.observe(1, elapsed: 39.25, at: 21414)
        let paused = replay.state.snapshot(at: 21414).decks[1]
        XCTAssertEqual(paused?.playing, false)
        let stopped = try XCTUnwrap(paused?.elapsed)
        XCTAssertEqual(stopped, 39.25, "Hold the reported pause position, not a whole-second label")
        XCTAssertGreaterThanOrEqual(stopped, beforePause)
        XCTAssertEqual(replay.state.snapshot(at: 21914).decks[1]?.elapsed, stopped)

        try replay.observe(1, elapsed: 19.75, at: 26000)
        let sought = replay.state.snapshot(at: 26250).decks[1]
        XCTAssertEqual(sought?.playing, false)
        XCTAssertEqual(sought?.elapsed, 19.75, "Apply the seek without starting the clock")
        try replay.observe(1, elapsed: 19.75, at: 39760)
        XCTAssertEqual(replay.state.snapshot(at: 39900).decks[1]?.elapsed, sought?.elapsed)

        try replay.observe(1, elapsed: 19.75, playing: true, at: 40003)
        let resumed = replay.state.snapshot(at: 40003).decks[1]
        XCTAssertEqual(resumed?.playing, true)
        XCTAssertEqual(resumed?.elapsed, sought?.elapsed, "Do not advance by time spent paused")
        try replay.observe(1, elapsed: 19.875, playing: true, at: 40128)
        XCTAssertEqual(replay.state.snapshot(at: 40253).decks[1]?.elapsed, 19.875)
    }

    func testSelectedHiddenDecksKeepTheirOwnObservationsThroughReentry() throws {
        var replay = try MigrationReplay(start: 10000)
        var panels = RigPanels()
        // #93 dumps 03/04/05: Four Decks -> One Deck -> Two Decks, with C/D still loaded.
        // The return to Four Decks and a C track replacement while hidden extend the trace.
        try replay.observe(3, elapsed: 191.54, at: 10000, overrides: ["title": "É o Bonde"])
        try replay.observe(4, elapsed: 59.84, at: 10000, overrides: ["title": "Scut 2"])
        try replay.observe(3, elapsed: 191.79, playing: true, at: 10250, overrides: ["title": "É o Bonde"])
        _ = panels.selection.select(3, on: .left)
        _ = panels.selection.select(4, on: .right)
        panels.readout = replay.state.snapshot(at: 10250)
        let hidden = panels.livePair
        XCTAssertEqual(hidden.left.deck, 3)
        XCTAssertEqual(hidden.left.elapsed, 191.79)
        XCTAssertEqual(hidden.left.playing, true)
        XCTAssertEqual(hidden.right.deck, 4)
        XCTAssertEqual(hidden.right.title, "Scut 2")
        XCTAssertEqual(hidden.right.elapsed, 59.84)

        try replay.observe(3, elapsed: 0, at: 11000, overrides: ["title": "New C", "load_generation": 2])
        try replay.observe(4, elapsed: 59.84, at: 11000, overrides: ["title": "Scut 2"])
        panels.readout = replay.state.snapshot(at: 11000)
        XCTAssertEqual(panels.livePair.left.title, "New C", "Do not wait for AX view changes to replace the title")
        panels.readout = replay.state.snapshot(at: 11250)
        let returned = panels.livePair
        XCTAssertEqual(returned.left.title, "New C")
        XCTAssertEqual(returned.left.elapsed, 0)
        XCTAssertEqual(returned.right.title, "Scut 2")
        XCTAssertEqual(returned.right.elapsed, 59.84)
        XCTAssertEqual(returned.right.playing, false)
    }

    func testRecordedAXGapsDoNotTurnIntoFeedTransportLagOrRenewAnotherDeck() throws {
        // #96 loaded-deck startup: 919 ms poll gap after a 664 ms read. #154 djay 6:
        // maximum idle gaps 805/795 ms; encoder burst gaps 948/951 ms. Replay those
        // intervals between publications, not as delays between publication and receipt.
        for gap in [919.0, 805.0, 795.0, 948.0, 951.0] {
            let baseline = 10000.0
            var replay = try MigrationReplay(start: baseline)
            try replay.observe(3, elapsed: 30, playing: true, at: baseline)
            try replay.observe(4, elapsed: 60, at: baseline)
            let next = baseline + gap
            XCTAssertEqual(replay.state.snapshot(at: next).decks[3]?.elapsed, 30, "No extrapolation during \(gap) ms")
            try replay.observe(3, elapsed: 30 + gap / 1000, playing: true, at: next)
            let readout = replay.state.snapshot(at: next + 30)
            XCTAssertEqual(readout.decks[3]?.elapsed, 30 + gap / 1000)
            XCTAssertEqual(readout.deckReadings[3]?.observationAgeMilliseconds, 30)
            XCTAssertEqual(readout.deckReadings[4]?.observationAgeMilliseconds, gap + 30)

            let stalled = replay.state.snapshot(at: baseline + 1100)
            XCTAssertEqual(stalled.health, "Live")
            XCTAssertEqual(stalled.decks[3]?.elapsed, readout.decks[3]?.elapsed)
            XCTAssertEqual(stalled.decks[4]?.notice, "Deck telemetry stale")
            XCTAssertNil(stalled.decks[4]?.elapsed, "C's fresh publication cannot renew D")
        }
    }
}

private struct MigrationReplay {
    private(set) var state = RigFeedState(phase: .open)
    private let decoder = HubFrame.makeDecoder()
    private var sequence: UInt64 = 1

    init(start: Double) throws {
        try deliver(rigSource(sequence, at: start), at: start)
    }

    mutating func observe(
        _ deck: Int, elapsed: Double, playing: Bool = false, at published: Double, overrides: [String: Any] = [:]
    ) throws {
        var fields: [String: Any] = ["state": playing ? "playing" : "paused", "playing": playing]
        fields.merge(overrides) { _, value in value }
        let frame = rigDeck(sequence, at: published, deck: deck, elapsed: elapsed, with: fields)
        try deliver(frame, at: published)
    }

    private mutating func deliver(_ fields: [String: Any], at time: Double) throws {
        let bytes = try JSONSerialization.data(withJSONObject: fields)
        try state.receive(decoder.decode(HubFrame.self, from: bytes), at: time)
        sequence += 1
    }
}
