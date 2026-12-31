@testable import DJRig
import Foundation
import XCTest

final class RigRelaunchTests: XCTestCase {
    @MainActor
    func testRelaunchWithFreshPeerStillReportsMissingDeckAndRecoversIndependently() throws {
        let feed = FakeRigFeed()
        let session = RigSession(feed: feed)
        let selection = RigSelection()
        session.start()
        var state = RigFeedState(phase: .open, requestedAt: 5000)
        try receive(rigSource(100, at: 5000), in: &state, at: 5000)
        try receive(paused(101, at: 5010, deck: 1, session: rigSession), in: &state, at: 5010)
        try receive(paused(102, at: 5010, deck: 2, session: rigSession), in: &state, at: 5010)
        feed.readout = state.snapshot(at: 5010)
        _ = session.sample(running: true, selection: selection)
        XCTAssertEqual(session.selectedPanelPair?.left.title, "Track 1")
        XCTAssertEqual(session.selectedPanelPair?.right.title, "Track 2")

        feed.resetOnStop = true
        session.replaceReceiver()
        state = RigFeedState(phase: .open, requestedAt: 6000)
        try receive(rigSource(1, at: 6000, session: otherRigSession), in: &state, at: 6000)
        try receive(paused(103, at: 6010, deck: 1, session: rigSession), in: &state, at: 6010)
        feed.readout = state.snapshot(at: 6010)
        _ = session.sample(running: true, selection: selection)
        XCTAssertEqual(session.selectedPanelPair?.left.notice, "Deck state unknown")
        XCTAssertEqual(session.selectedPanelPair?.right.notice, "Deck state unknown")
        XCTAssertTrue(session.allowsManualMIDIAndFeedback)

        try receive(paused(2, at: 6020, deck: 2), in: &state, at: 6020)
        try receive(empty(3, at: 6020, deck: 3), in: &state, at: 6020)
        try receive(empty(4, at: 6020, deck: 4), in: &state, at: 6020)
        feed.readout = state.snapshot(at: 6020)
        let missing = session.sample(running: true, selection: selection)
        XCTAssertEqual(session.selectedPanelPair?.left.notice, "Deck state unknown")
        XCTAssertEqual(session.selectedPanelPair?.right.title, "Track 2")
        XCTAssertEqual(missing.resolvedLoad(for: 2)?.session, otherRigSession)
        XCTAssertNil(missing.resolvedLoad(for: 1))
        XCTAssertTrue(missing.needsSenderRefresh, "Fresh Deck B must not hide the absent Deck A from recovery")
        XCTAssertEqual(missing.recoveryStatus(for: 1), "No deck frame received")
        XCTAssertEqual(missing.recoveryStatus(for: 2), "Track 2 — Artist")
        XCTAssertFalse(missing.hasManualRefreshTrigger, "A sparse report must not loosen the manual restart gate")
        XCTAssertTrue(missing.recoveryInstructions.contains("Unverified: Deck A."))
        XCTAssertTrue(missing.recoveryInstructions.contains("Wait for fresh deck data"))
        XCTAssertEqual(
            missing.deckDataGuidance(for: [1, 2]), "Deck data is missing or stale. Wait for fresh deck data."
        )
        XCTAssertNil(missing.deckDataGuidance(for: [2, 3]), "A missing unselected deck is not a monitor problem")
        XCTAssertNil(missing.stoppedStartupEvidence)

        try assertStaleSideRecovers(in: &state, feed: feed, session: session, selection: selection)
    }

    func testColdReceiverDistinguishesMissingUnobservedAndUnknownDecks() throws {
        var state = RigFeedState(phase: .open, requestedAt: 6000)
        let disconnected = state.snapshot(at: 6000)
        XCTAssertEqual(disconnected.recoveryStatus(for: 1), "Receiver not connected")
        XCTAssertNil(disconnected.deckDataGuidance(for: [1, 2]))
        try receive(rigSource(1, at: 6000, session: otherRigSession), in: &state, at: 6000)
        let cold = state.snapshot(at: 6000)
        XCTAssertTrue(cold.deckDataGuidance(for: [1, 2])?.contains("Wait for fresh deck data") == true)
        XCTAssertTrue(cold.hasManualRefreshTrigger, "The confirmed cold path is still available")
        let unknown: [String: Any] = [
            "session_id": otherRigSession, "state": "unknown", "loaded": NSNull(), "title": "Unverified",
            "playing": NSNull(), "playing_source": NSNull()
        ]
        let unobserved = unknown.merging(["observation_age_ms": NSNull()]) { _, age in age }
        try receive(rigDeck(2, at: 6010, deck: 2, with: unobserved), in: &state, at: 6010)
        try receive(rigDeck(3, at: 6010, deck: 3, with: unknown), in: &state, at: 6010)
        try receive(empty(4, at: 6010, deck: 4), in: &state, at: 6010)

        let readout = state.snapshot(at: 6010)
        XCTAssertEqual(readout.recoveryStatus(for: 1), "No deck frame received")
        XCTAssertEqual(readout.recoveryStatus(for: 2), "No live deck observation")
        XCTAssertEqual(readout.recoveryStatus(for: 3), "Deck state unknown")
        XCTAssertEqual(readout.recoveryStatus(for: 4), "No track loaded")
        XCTAssertNil(readout.freshReading(2))
        XCTAssertNotNil(readout.freshReading(3))
        XCTAssertNil(readout.resolvedLoad(for: 3))
        XCTAssertNil(readout.stoppedStartupEvidence)

        try receive(empty(5, at: 6020, deck: 1), in: &state, at: 6020)
        let incomplete = state.snapshot(at: 6020)
        XCTAssertFalse(incomplete.hasManualRefreshTrigger, "Unobserved Deck B is not a fresh reading")
        XCTAssertTrue(incomplete.recoveryInstructions.contains("Wait for fresh deck data"))

        try receive(empty(6, at: 6030, deck: 2), in: &state, at: 6030)
        XCTAssertTrue(state.snapshot(at: 6030).hasManualRefreshTrigger, "Deck C is freshly reported as unknown")

        let stale = unknown.merging(["state": "stale"]) { _, state in state }
        try receive(rigDeck(7, at: 6040, deck: 3, with: stale), in: &state, at: 6040)
        let staleDeck = state.snapshot(at: 6040)
        XCTAssertFalse(staleDeck.hasManualRefreshTrigger, "A recent stale frame is not fresh evidence")
        XCTAssertEqual(
            staleDeck.deckDataGuidance(for: [3, 4]), "Deck data is missing or stale. Wait for fresh deck data."
        )
    }

    func testLiveUnknownDecksDoNotSuggestRepairingTheOSCConnection() throws {
        var state = RigFeedState(phase: .open, requestedAt: 6000)
        try receive(rigSource(1, at: 6000, session: otherRigSession), in: &state, at: 6000)
        let unknown: [String: Any] = [
            "session_id": otherRigSession, "state": "unknown", "loaded": NSNull(), "title": NSNull(),
            "playing": NSNull(), "playing_source": NSNull()
        ]
        for deck in 1 ... 4 {
            try receive(rigDeck(UInt64(deck + 1), at: 6010, deck: deck, with: unknown), in: &state, at: 6010)
        }

        let live = state.snapshot(at: 6010)
        let guidance = try XCTUnwrap(live.deckDataGuidance(for: [1, 2]))
        XCTAssertTrue(guidance.contains("OSC is live, but deck loads aren’t verified"))
        XCTAssertTrue(guidance.contains("without changing tracks"))
        let recovery = live.recoveryInstructions
        XCTAssertTrue(recovery.contains(guidance))
        XCTAssertFalse(recovery.contains("127.0.0.1"))
        XCTAssertFalse(recovery.contains("Refresh titles"))
        XCTAssertFalse(live.hasLiveDeckData)
        XCTAssertNil(live.resolvedLoad(for: 1))

        try receive(empty(6, at: 6020, deck: 3), in: &state, at: 6020)
        try receive(empty(7, at: 6020, deck: 4), in: &state, at: 6020)
        let mixed = state.snapshot(at: 6020)
        XCTAssertEqual(mixed.deckDataGuidance(for: [3, 4]), "Load a track in djay to see it here.")
        XCTAssertEqual(mixed.deckDataGuidance(for: [1, 2]), guidance)
    }

    func testAllFourFreshEmptyDecksNeedNoRefreshAfterRelaunch() throws {
        var state = RigFeedState(phase: .open, requestedAt: 6000)
        try receive(rigSource(1, at: 6000, session: otherRigSession), in: &state, at: 6000)
        for deck in 1 ... 4 {
            try receive(empty(UInt64(deck + 1), at: 6010, deck: deck), in: &state, at: 6010)
        }

        let readout = state.snapshot(at: 6010)
        for deck in 1 ... 4 {
            XCTAssertEqual(readout.recoveryStatus(for: deck), "No track loaded")
            XCTAssertNil(readout.resolvedLoad(for: deck))
        }
        XCTAssertFalse(readout.needsSenderRefresh)
        XCTAssertFalse(readout.hasManualRefreshTrigger)
        XCTAssertNil(readout.stoppedStartupEvidence)
        XCTAssertEqual(readout.recoveryInstructions, "All four decks have current data.")

        let expired = state.snapshot(at: 7010)
        XCTAssertTrue(expired.needsSenderRefresh)
        XCTAssertEqual(expired.recoveryStatus(for: 1), "Deck telemetry stale")
        XCTAssertTrue(expired.deckDataGuidance(for: [1, 2])?.contains("After the set, check djay’s Enable OSC") == true)
    }

    func testRelaunchRefreshRequiresStoppedEvidenceAndRevokesOnPlayback() throws {
        var recovery = RigTitleRecovery()
        XCTAssertTrue(recovery.receiverExited(1, at: 6, inhibit: false))
        var state = RigFeedState(phase: .open, requestedAt: 6000)
        try receive(rigSource(1, at: 6000, session: otherRigSession), in: &state, at: 6000)
        var sequence: UInt64 = 2
        for time in [6000.0, 6500, 7000, 7100, 7600, 8100] {
            let verified = time >= 7100
            let readout = try refreshSample(in: &state, sequence: &sequence, at: time, verified: verified)
            XCTAssertFalse(readout.playbackDetected)
            XCTAssertEqual(readout.stoppedStartupEvidence != nil, verified)
            XCTAssertNil(readout.resolvedLoad(for: 1), "Stationary timing never establishes a load")
            XCTAssertEqual(
                recovery.observeStartup(readout, eligible: true, focused: { true }, at: time / 1000),
                time == 8100
            )
        }
        XCTAssertNotNil(recovery.startupAttempt)

        try receive(rigDeck(sequence, at: 8200, deck: 2, with: [
            "session_id": otherRigSession, "title": "Track 2"
        ]), in: &state, at: 8200)
        let playing = state.snapshot(at: 8200)
        XCTAssertEqual(playing.freshReading(2)?.observedPlaying, true)
        XCTAssertTrue(playing.playbackDetected)
        XCTAssertNil(playing.stoppedStartupEvidence)
        XCTAssertFalse(recovery.observeStartup(playing, eligible: true, focused: { true }, at: 8.2))
        XCTAssertNil(recovery.startupAttempt)
    }

    @MainActor
    private func assertStaleSideRecovers(
        in state: inout RigFeedState, feed: FakeRigFeed, session: RigSession, selection: RigSelection
    ) throws {
        try receive(paused(5, at: 6030, deck: 1), in: &state, at: 6030)
        feed.readout = state.snapshot(at: 6030)
        let complete = session.sample(running: true, selection: selection)
        XCTAssertEqual(session.selectedPanelPair?.left.title, "Track 1")
        XCTAssertFalse(complete.needsSenderRefresh)

        try receive(paused(6, at: 7030, deck: 2), in: &state, at: 7030)
        try receive(empty(7, at: 7030, deck: 3), in: &state, at: 7030)
        try receive(empty(8, at: 7030, deck: 4), in: &state, at: 7030)
        feed.readout = state.snapshot(at: 7030)
        let stale = session.sample(running: true, selection: selection)
        XCTAssertEqual(session.selectedPanelPair?.left.notice, "Deck telemetry stale")
        XCTAssertEqual(session.selectedPanelPair?.right.title, "Track 2")
        XCTAssertNil(stale.freshReading(1))
        XCTAssertNil(stale.resolvedLoad(for: 1))
        XCTAssertTrue(stale.needsSenderRefresh)
        XCTAssertEqual(stale.recoveryStatus(for: 1), "Deck telemetry stale")
        XCTAssertEqual(stale.recoveryStatus(for: 2), "Track 2 — Artist")
        XCTAssertFalse(stale.hasManualRefreshTrigger, "Paused Deck B cannot verify stale Deck A")
        XCTAssertTrue(stale.recoveryInstructions.contains("Unverified: Deck A."))
        XCTAssertTrue(stale.recoveryInstructions.contains("Wait for fresh deck data"))
        XCTAssertNil(stale.stoppedStartupEvidence)

        try receive(paused(9, at: 7040, deck: 1), in: &state, at: 7040)
        feed.readout = state.snapshot(at: 7040)
        let recovered = session.sample(running: true, selection: selection)
        XCTAssertEqual(session.selectedPanelPair?.left.title, "Track 1")
        XCTAssertEqual(session.selectedPanelPair?.right.title, "Track 2")
        XCTAssertEqual(recovered.resolvedLoad(for: 1)?.session, otherRigSession)
        XCTAssertFalse(recovered.needsSenderRefresh)
    }

    private func refreshSample(
        in state: inout RigFeedState, sequence: inout UInt64, at time: Double, verified: Bool
    ) throws -> RigReadout {
        try receive(rigDeck(sequence, at: time, deck: 1, with: [
            "session_id": otherRigSession, "state": "unknown", "loaded": NSNull(), "title": NSNull(),
            "playing": false, "playing_source": verified ? "inferred" as Any : NSNull()
        ]), in: &state, at: time)
        sequence += 1
        try receive(paused(sequence, at: time, deck: 2), in: &state, at: time)
        for deck in 3 ... 4 {
            sequence += 1
            try receive(empty(sequence, at: time, deck: deck), in: &state, at: time)
        }
        sequence += 1
        return state.snapshot(at: time)
    }

    private func paused(
        _ sequence: UInt64, at time: Double, deck: Int, session: String = otherRigSession
    ) -> [String: Any] {
        rigDeck(sequence, at: time, deck: deck, with: [
            "session_id": session, "state": "paused", "playing": false, "title": "Track \(deck)",
            "identity": "resolved", "track_id": "track-\(deck)"
        ])
    }

    private func empty(_ sequence: UInt64, at time: Double, deck: Int) -> [String: Any] {
        rigDeck(sequence, at: time, deck: deck, with: [
            "session_id": otherRigSession, "state": "unloaded", "loaded": false, "playing": false,
            "title": NSNull()
        ])
    }

    private func receive(_ record: [String: Any], in state: inout RigFeedState, at time: Double) throws {
        let data = try JSONSerialization.data(withJSONObject: record)
        let frame = try HubFrame.makeDecoder().decode(HubFrame.self, from: data)
        state.receive(frame, at: time)
    }
}
