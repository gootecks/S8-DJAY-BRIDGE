@testable import DJRig
import XCTest

@MainActor
extension RigFeedTests {
    func testUnknownReplacementDecksWaitForTheirOwnFreshTitles() throws {
        let feed = FakeRigFeed()
        let session = RigSession(feed: feed)
        let selection = RigSelection(left: 3, right: 2)
        session.start()
        var state = RigFeedState(phase: .open)
        try deliver(rigSource(1, at: 5000), to: &state)
        for deck in 1 ... 4 {
            try deliver(rigDeck(UInt64(deck + 1), at: 5010, deck: deck, with: [
                "state": "paused", "playing": false, "title": "Old \(deck)"
            ]), to: &state)
        }
        feed.readout = state.snapshot(at: 5010)
        _ = session.sample(running: true, selection: selection)
        XCTAssertEqual(session.selectedPanelPair?.left.title, "Old 3")
        feed.resetOnStop = true
        session.replaceReceiver()
        _ = session.sample(running: true, selection: selection)
        XCTAssertNil(session.selectedPanelPair?.left.title)
        XCTAssertNil(session.selectedPanelPair?.right.title)
        XCTAssertTrue(session.allowsManualMIDIAndFeedback)

        state = RigFeedState(phase: .open, requestedAt: 6000)
        try deliver(rigSource(1, at: 6000, session: otherRigSession), to: &state)
        for deck in 1 ... 4 {
            try deliver(rigDeck(UInt64(deck + 1), at: 6010, deck: deck, with: [
                "session_id": otherRigSession, "state": "unknown", "loaded": NSNull(),
                "load_generation": 0, "playing": false, "playing_source": "inferred",
                "title": NSNull(), "artist": NSNull()
            ]), to: &state)
        }
        feed.readout = state.snapshot(at: 6010)
        let unknown = session.sample(running: true, selection: selection)
        XCTAssertNotNil(unknown.stoppedStartupEvidence)
        assertSingleRefresh(unknown)
        XCTAssertNil(session.selectedPanelPair?.left.title)
        XCTAssertNil(session.selectedPanelPair?.right.title)

        for (deck, title) in [(2, "Duro"), (3, "La Noche 2")] {
            try deliver(rigDeck(UInt64(deck + 4), at: 6100, deck: deck, with: [
                "session_id": otherRigSession, "state": "paused", "playing": false, "title": title
            ]), to: &state)
            feed.readout = state.snapshot(at: 6100)
            _ = session.sample(running: true, selection: selection)
            XCTAssertEqual(session.selectedPanelPair?.right.title, "Duro")
            XCTAssertEqual(session.selectedPanelPair?.left.title, deck == 3 ? "La Noche 2" : nil)
        }
    }

    private func assertSingleRefresh(_ unknown: RigReadout) {
        var recovery = RigForwardingRecovery()
        recovery.lostReceiver(after: RigReadout(health: "Offline", decks: [:]), at: 6)
        XCTAssertFalse(recovery.observe(unknown, bundled: true, at: 6.01))
        XCTAssertFalse(recovery.observe(unknown, bundled: true, at: 6.51))
        XCTAssertTrue(recovery.observe(unknown, bundled: true, at: 7.02))
        recovery.finish()
        XCTAssertFalse(recovery.observe(unknown, bundled: true, at: 7.52))
        XCTAssertFalse(recovery.observe(unknown, bundled: true, at: 8.02))
        XCTAssertFalse(recovery.observe(unknown, bundled: true, at: 8.52))
    }

    func testPairedAndSpacedLoadsPreserveBothDecksThroughPanelSampling() throws {
        for spacing in [0.0, 500.0] {
            let feed = FakeRigFeed()
            let session = RigSession(feed: feed)
            session.start()
            var state = RigFeedState(phase: .open)
            try deliver(rigSource(1, at: 5000), to: &state)
            let track: [String: Any] = [
                "title": "Tranki", "artist": "Artist", "identity": "resolved", "track_id": "same-track",
                "playing": false, "state": "paused", "load_generation": 2
            ]
            try deliver(rigDeck(2, at: 5010, deck: 1, elapsed: 3, with: track), to: &state)
            if spacing > 0 {
                feed.readout = state.snapshot(at: 5260)
                _ = session.sample(running: true, selection: RigSelection())
                XCTAssertEqual(session.selectedPanelPair?.left.title, "Tranki")
                XCTAssertNil(session.selectedPanelPair?.right.title)
            }
            try deliver(rigDeck(3, at: 5010 + spacing, deck: 2, elapsed: 9, with: track), to: &state)
            feed.readout = state.snapshot(at: 5010 + spacing)
            let readout = session.sample(running: true, selection: RigSelection())
            XCTAssertEqual(readout.resolvedLoad(for: 1)?.track, "same-track")
            XCTAssertEqual(readout.resolvedLoad(for: 2)?.track, "same-track")
            XCTAssertEqual(session.selectedPanelPair?.left.title, "Tranki")
            XCTAssertEqual(session.selectedPanelPair?.left.elapsed, 3)
            XCTAssertEqual(session.selectedPanelPair?.right.title, "Tranki")
            XCTAssertEqual(session.selectedPanelPair?.right.elapsed, 9)
        }
    }
}

extension RigFeedTests {
    private func parked(
        session: String = rigSession, missing: Bool = true, pairedLoad: Bool = false, fourth: [String: Any] = [:]
    ) throws -> RigReadout {
        var state = RigFeedState(phase: .open)
        try deliver(rigSource(1, at: 5000, session: session), to: &state)
        for deck in 1 ... 4 {
            var fields: [String: Any] = [
                "session_id": session, "state": "paused", "playing": false, "title": "Tranki",
                "load_generation": (missing || pairedLoad) && deck <= 2 ? 2 : 1
            ]
            if missing, deck == 1 {
                fields["title"] = NSNull()
                fields["artist"] = NSNull()
            }
            if deck == 4 {
                fields.merge(fourth) { $1 }
            }
            try deliver(rigDeck(UInt64(deck + 1), at: 5010, deck: deck, with: fields), to: &state)
        }
        return state.snapshot(at: 5010)
    }

    private func deferredReplacement(_ replacement: RigReadout) throws -> RigForwardingRecovery {
        var recovery = RigForwardingRecovery()
        try recovery.lostReceiver(after: parked(session: otherRigSession, missing: false), at: 0)
        XCTAssertFalse(recovery.observe(replacement, bundled: true, at: 0))
        XCTAssertFalse(recovery.observe(replacement, bundled: true, at: 0.5))
        XCTAssertTrue(recovery.observe(replacement, bundled: true, at: 1))
        XCTAssertTrue(recovery.waitForFocus())
        recovery.finish()
        XCTAssertFalse(recovery.permitted)
        return recovery
    }

    func testFocusReturnAfterStartupRequiresFreshEvidenceAndRefreshesOnlyOnce() throws {
        let replacement = try parked()
        var recovery = try deferredReplacement(replacement)
        for now in [2.0, 45, 45.5, 46] {
            XCTAssertFalse(recovery.observe(replacement, bundled: true, at: now) { false })
        }
        XCTAssertTrue(recovery.waitingForFocus)
        XCTAssertFalse(recovery.observe(replacement, bundled: true, at: 46.1) { true })
        XCTAssertFalse(recovery.observe(replacement, bundled: true, at: 46.6) { true })
        XCTAssertTrue(recovery.observe(replacement, bundled: true, at: 47.1) { true })
        XCTAssertTrue(recovery.permitted)
        recovery.finish()
        XCTAssertFalse(recovery.observe(replacement, bundled: true, at: 48) { false })
        for now in [49.0, 49.5, 50] {
            XCTAssertFalse(recovery.observe(replacement, bundled: true, at: now) { true })
        }
    }

    func testPlaybackBeforeOrOnFocusReturnPermanentlyCancelsDeferredRefresh() throws {
        let replacement = try parked()
        let moving = try parked(fourth: ["playing": true, "state": "playing"])
        for focused in [false, true] {
            var recovery = try deferredReplacement(replacement)
            XCTAssertFalse(recovery.observe(moving, bundled: true, at: 45) { focused })
            XCTAssertFalse(recovery.waitingForFocus)
            for now in [46.0, 46.5, 47] {
                XCTAssertFalse(recovery.observe(replacement, bundled: true, at: now) { true })
            }
        }
    }

    func testUncertainDeckRequiresFreshStableEvidenceAfterActivation() throws {
        let replacement = try parked()
        var recovery = try deferredReplacement(replacement)
        let uncertain = try parked(fourth: ["time": NSNull()])
        XCTAssertFalse(recovery.observe(replacement, bundled: true, at: 46.5))
        XCTAssertFalse(recovery.observe(uncertain, bundled: true, at: 47))
        XCTAssertFalse(recovery.observe(replacement, bundled: true, at: 47.5))
        XCTAssertFalse(recovery.observe(replacement, bundled: true, at: 48))
        XCTAssertTrue(recovery.observe(replacement, bundled: true, at: 48.5))
    }

    func testChangedReceiverOrLoadCancelsDeferredRefreshEvenIfStateReturns() throws {
        let replacement = try parked()
        let changed = try parked(fourth: ["load_generation": 3])
        let other = try parked(session: otherRigSession)
        for (reading, bundled) in [(replacement, false), (changed, true), (other, true)] {
            var recovery = try deferredReplacement(replacement)
            XCTAssertFalse(recovery.observe(reading, bundled: bundled, at: 2) { false })
            XCTAssertFalse(recovery.waitingForFocus)
            for now in [3.0, 3.5, 4] {
                XCTAssertFalse(recovery.observe(replacement, bundled: true, at: now) { true })
            }
        }
    }

    func testColdLaunchDefersForFocusUntilStableAgain() throws {
        let readout = try parked()
        var recovery = RigTitleRecovery()
        recovery.begin(at: 0)
        for now in [0.0, 0.5] {
            XCTAssertFalse(recovery.observeStartup(readout, eligible: true, focused: { false }, at: now))
        }
        XCTAssertTrue(recovery.observeStartup(readout, eligible: true, focused: { false }, at: 1))
        guard recovery.deferStartupReceiver() else {
            return XCTFail("A qualified cold launch should wait for focus")
        }
        for now in [2.0, 45, 45.5, 46] {
            XCTAssertFalse(recovery.observeStartup(readout, eligible: true, focused: { false }, at: now))
        }
        XCTAssertTrue(recovery.waitingForFocus)
        for now in [46.5, 47.0] {
            XCTAssertFalse(recovery.observeStartup(readout, eligible: true, focused: { true }, at: now))
        }
        XCTAssertTrue(recovery.observeStartup(readout, eligible: true, focused: { true }, at: 47.5))
        for now in [48.5, 49, 49.5, 50] {
            XCTAssertFalse(recovery.observeStartup(readout, eligible: true, focused: { true }, at: now))
        }
    }

    private func coldLaunchWaitingForEditor(_ readout: RigReadout) -> RigTitleRecovery {
        var recovery = RigTitleRecovery()
        recovery.begin(at: 0)
        for now in [0.0, 0.5, 1] {
            XCTAssertEqual(
                recovery.observeStartup(readout, eligible: true, focused: { true }, editorRunning: { true }, at: now),
                now == 1
            )
        }
        XCTAssertTrue(recovery.deferStartupReceiver(for: .editor))
        return recovery
    }

    func testColdLaunchWaitsForEditorThenFocusAndResumesOnce() throws {
        let readout = try parked()
        var recovery = coldLaunchWaitingForEditor(readout)
        for now in [2.0, 45, 45.5, 46] {
            XCTAssertFalse(
                recovery.observeStartup(readout, eligible: true, focused: { true }, editorRunning: { true }, at: now)
            )
        }
        XCTAssertTrue(recovery.waitingForEditor)
        for now in [47.0, 80, 80.5, 81] {
            XCTAssertFalse(recovery.observeStartup(readout, eligible: true, focused: { false }, at: now))
        }
        XCTAssertFalse(recovery.waitingForEditor)
        XCTAssertTrue(recovery.waitingForFocus)
        for now in [81.5, 82] {
            XCTAssertFalse(recovery.observeStartup(readout, eligible: true, focused: { true }, at: now))
        }
        XCTAssertTrue(recovery.observeStartup(readout, eligible: true, focused: { true }, at: 82.5))
        for now in [83.5, 84, 84.5, 85] {
            XCTAssertFalse(recovery.observeStartup(readout, eligible: true, focused: { true }, at: now))
        }
    }

    func testColdLaunchEditorDeferralCancelsWhenSafetyOrIdentityChanges() throws {
        let readout = try parked()
        let interruptions = try [
            (readout, false),
            (parked(fourth: ["playing": true, "state": "playing"]), true),
            (parked(session: otherRigSession), true),
            (parked(fourth: ["load_generation": 3]), true),
            (parked(missing: false, pairedLoad: true), true)
        ]
        for (interrupted, eligible) in interruptions {
            var recovery = coldLaunchWaitingForEditor(readout)
            XCTAssertFalse(recovery.observeStartup(readout, eligible: true, focused: { true }, at: 45))
            XCTAssertFalse(recovery.observeStartup(interrupted, eligible: eligible, focused: { true }, at: 45.5))
            XCTAssertFalse(recovery.waitingForEditor)
            XCTAssertFalse(recovery.waitingForFocus)
            for now in [46.0, 46.5, 47] {
                XCTAssertFalse(recovery.observeStartup(readout, eligible: true, focused: { true }, at: now))
            }
        }
    }

    func testEditorDeferralRequiresAReservedColdLaunchAttempt() throws {
        let readout = try parked()
        var recovery = RigTitleRecovery()
        recovery.begin(at: 0)
        XCTAssertFalse(recovery.deferStartupReceiver())
        XCTAssertFalse(recovery.deferStartupReceiver(for: .editor))
        XCTAssertTrue(recovery.receiverExited(1, at: 0, inhibit: false))
        for now in [0.0, 0.5, 1] {
            XCTAssertEqual(recovery.observeStartup(readout, eligible: true, focused: { true }, at: now), now == 1)
        }
        XCTAssertFalse(recovery.deferStartupReceiver(for: .editor))
        XCTAssertFalse(recovery.waitingForEditor)
    }

    private func deferredIdleReceiver(_ replacement: RigReadout) -> RigTitleRecovery {
        var recovery = RigTitleRecovery()
        XCTAssertTrue(recovery.receiverExited(1, at: 0, inhibit: false))
        for now in [0.0, 0.5] {
            XCTAssertFalse(recovery.observeStartup(replacement, eligible: true, focused: { false }, at: now))
        }
        XCTAssertTrue(recovery.observeStartup(replacement, eligible: true, focused: { false }, at: 1))
        XCTAssertTrue(recovery.deferStartupReceiver())
        XCTAssertTrue(recovery.waitingForFocus)
        return recovery
    }

    func testIdleWaitCannotResumeAfterIneligibilityChangedLoadOrPlayback() throws {
        let replacement = try parked()
        let changed = try parked(fourth: ["load_generation": 3])
        let playing = try parked(fourth: ["playing": true, "state": "playing"])
        for (reading, eligible) in [(replacement, false), (changed, true), (playing, true)] {
            var recovery = deferredIdleReceiver(replacement)
            XCTAssertFalse(recovery.observeStartup(reading, eligible: eligible, focused: { false }, at: 2))
            XCTAssertFalse(recovery.waitingForFocus)
            for now in [3.0, 3.5, 4] {
                XCTAssertFalse(recovery.observeStartup(replacement, eligible: true, focused: { true }, at: now))
            }
        }
    }

    func testNewReceiverLossReplacesIdleWaitRatherThanExtendingIt() throws {
        let replacement = try parked()
        var recovery = deferredIdleReceiver(replacement)
        XCTAssertTrue(recovery.receiverExited(2, at: 2, inhibit: false))
        XCTAssertFalse(recovery.waitingForFocus)
        for now in [45.0, 45.5, 46] {
            XCTAssertFalse(recovery.observeStartup(replacement, eligible: true, focused: { true }, at: now))
        }
    }

    func testIdleReceiverRetryExpiresAfterThirtySecondsOfFocus() throws {
        let replacement = try parked()
        var recovery = deferredIdleReceiver(replacement)
        for now in [45.0, 74, 74.5, 75, 75.5] {
            XCTAssertFalse(recovery.observeStartup(replacement, eligible: true, focused: { true }, at: now))
        }
    }

    func testNewUntitledLoadArmsOnceAndDoesNotBorrowTheOtherTitle() throws {
        var recovery = RigForwardingRecovery()
        let clean = try parked(missing: false)
        let paired = try parked()
        XCTAssertFalse(recovery.observe(clean, bundled: true, at: 0))
        XCTAssertFalse(recovery.observe(paired, bundled: true, at: 1))
        XCTAssertNil(paired.decks[1]?.title)
        XCTAssertEqual(paired.decks[2]?.title, "Tranki")
        XCTAssertTrue(paired.recoveryInstructions.contains("Deck A"))
        XCTAssertFalse(paired.recoveryInstructions.contains("Deck B"))
        XCTAssertFalse(recovery.observe(paired, bundled: true, at: 1.5))
        XCTAssertTrue(recovery.observe(paired, bundled: true, at: 2))
        XCTAssertTrue(recovery.permitted)
        let changed = try parked(fourth: ["load_generation": 3])
        XCTAssertFalse(recovery.observe(changed, bundled: true, at: 2.1))
        XCTAssertFalse(recovery.permitted)
        XCTAssertFalse(recovery.observe(paired, bundled: true, at: 2.2))
        XCTAssertFalse(recovery.permitted)
    }

    func testForwardingRefusesExternalReplayedMovingAndUncertainDecks() throws {
        let old = try parked(session: otherRigSession, missing: false)
        let uncertain = try parked(fourth: ["time": NSNull()])
        let playing = try parked(fourth: ["playing": true, "state": "playing"])
        let replacement = try parked()
        let replay = try parked(session: otherRigSession)
        for (reading, bundled) in [(replacement, false), (replay, true), (uncertain, true), (playing, true)] {
            var recovery = RigForwardingRecovery()
            recovery.lostReceiver(after: old, at: 0)
            for tick in 0 ... 4 {
                XCTAssertFalse(recovery.observe(reading, bundled: bundled, at: Double(tick) / 2))
                XCTAssertFalse(recovery.permitted)
            }
        }
        var recovery = RigForwardingRecovery()
        recovery.lostReceiver(after: playing, at: 0)
        for tick in 0 ... 4 {
            XCTAssertFalse(recovery.observe(replacement, bundled: true, at: Double(tick) / 2))
        }
    }

    func testFreshLateTitleOrProviderChangeCancelsForwardingAttempt() throws {
        let old = try parked(session: otherRigSession, missing: false)
        let replacement = try parked()
        let late = try parked(missing: false)
        for (reading, bundled) in [(late, true), (replacement, false), (old, true)] {
            var recovery = RigForwardingRecovery()
            recovery.lostReceiver(after: old, at: 0)
            XCTAssertFalse(recovery.observe(replacement, bundled: true, at: 0))
            XCTAssertFalse(recovery.observe(replacement, bundled: true, at: 0.5))
            XCTAssertTrue(recovery.observe(replacement, bundled: true, at: 1))
            XCTAssertFalse(recovery.observe(reading, bundled: bundled, at: 1.1))
            XCTAssertFalse(recovery.permitted)
        }
    }

    @MainActor
    func testOnlyOwnExactBundledBridgeChildIsExempt() {
        let bundle = URL(fileURLWithPath: "/Applications/DJ Rig.app")
        let executable = bundle.appendingPathComponent("Contents/MacOS/" + RigBridgeOwnership.name)
        let other = URL(fileURLWithPath: "/Applications/DJ Rig.app.backup/Contents/MacOS/" + RigBridgeOwnership.name)
        func owns(_ path: String, parent: pid_t = 12, expected: URL) -> Bool {
            RigBridgeOwnership.isOwned(path: path, parent: parent, executable: expected, bundle: bundle, pid: 12)
        }
        XCTAssertTrue(owns(executable.path, expected: executable))
        XCTAssertFalse(owns(executable.path, parent: 14, expected: executable))
        XCTAssertFalse(owns(other.path, expected: executable))
        XCTAssertFalse(owns(other.path, expected: other))
        XCTAssertFalse(RigBridgeOwnership.allowsRefresh(owners: [RigBridgeOwnership.name, "S8Host"], forwarding: true))
        XCTAssertFalse(RigBridgeOwnership.allowsRefresh(owners: [], forwarding: true))
        XCTAssertFalse(RigBridgeOwnership.allowsRefresh(owners: [RigBridgeOwnership.name], forwarding: false))
    }
}
