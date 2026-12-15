import Combine
@testable import DJRig
import Foundation
@testable import S8Views
import XCTest

/// Uses a temporary proof manifest, synthetic deck-state frames, and the real panel record pipe.
@MainActor
final class WorkspaceCaptureWaveformTests: XCTestCase {
    let originalID = "fixture-verified-recording"

    func testVerifiedDeckCZoomAndDeckDBrowserStayIndependentAfterReplacement() async throws {
        let cache = try makeProofCache()
        let reading = verifiedReading()
        let tile = try loadVerifiedTile(cache, reading: reading)
        let workspace = try makeWorkspace(cache: cache)
        await workspace.right.settle()

        var replay = WaveformCaptureReplay()
        try replay.deliver(rigSource(1, at: 5000), at: 5000)
        try replay.deliver(rigDeck(2, at: 5005, deck: 4), at: 5005)
        try replay.deliver(recording(3, at: 5010), at: 5010)
        let original = replay.read(at: 5010, in: workspace)
        XCTAssertEqual(original.deckReadings[3]?.trackID, originalID)
        let controls = attach(workspace)
        let zoomed = try captureBrowsingAndZoom(workspace, controls: controls, decks: original.decks, tile: tile)
        let timingOnly = try captureWithoutProof(workspace, decks: original.decks)
        XCTAssertNotEqual(zoomed[.left]?.bytes, timingOnly[.left]?.bytes, "Verified peaks must reach the record pipe")
        XCTAssertEqual(zoomed[.right]?.bytes, timingOnly[.right]?.bytes)

        try assertReplacements(in: workspace, controls: controls, replay: &replay, reference: timingOnly)
        XCTAssertEqual(cache.latest(for: reading).tiles.count, 1, "The old proof was retained, not deleted")
    }

    private func captureBrowsingAndZoom(
        _ workspace: RigWorkspace, controls: RigControls, decks: [Int: DeckSnapshot], tile: WaveformTile
    ) throws -> [PanelSide: CapturedRecord] {
        let reading = verifiedReading()
        let initial = try captureWorkspace(workspace, decks: decks)
        let deck = workspace.input(.left, decks: decks)
        XCTAssertEqual(deck.page, .deck)
        XCTAssertEqual(deck.deck.deck, 3)
        try assertWaveform(deck, reading: reading, tile: tile, zoom: 8)
        XCTAssertEqual(try selectedTrack(workspace.input(.right, decks: decks)), "browse-0")

        controls.handle("S8_RIG browse right 1")
        let browsing = try captureWorkspace(workspace, decks: decks)
        XCTAssertEqual(try selectedTrack(workspace.input(.right, decks: decks)), "browse-1")
        XCTAssertEqual(browsing[.left]?.bytes, initial[.left]?.bytes)
        XCTAssertNotEqual(browsing[.right]?.bytes, initial[.right]?.bytes)
        try export(browsing, named: "verified")

        controls.handle("S8_CONTROL screen_encoder left 2 100")
        controls.handle("S8_CONTROL screen_encoder left 2 400")
        let zoomed = try captureWorkspace(workspace, decks: decks)
        try assertWaveform(workspace.input(.left, decks: decks), reading: reading, tile: tile, zoom: 4)
        XCTAssertNotEqual(zoomed[.left]?.bytes, browsing[.left]?.bytes)
        XCTAssertEqual(zoomed[.right]?.bytes, browsing[.right]?.bytes)
        try export(zoomed, named: "zoomed")

        controls.handle("S8_CONTROL screen_encoder left 2 -500")
        let reversed = try captureWorkspace(workspace, decks: decks)
        XCTAssertEqual(reversed[.left]?.bytes, browsing[.left]?.bytes)
        XCTAssertEqual(reversed[.right]?.bytes, browsing[.right]?.bytes)

        controls.handle("S8_CONTROL screen_encoder left 2 250")
        controls.handle("S8_CONTROL screen_encoder left 2 250")
        controls.handle("S8_RIG deck left 1")
        controls.handle("S8_CONTROL screen_encoder left 2 -500")
        controls.handle("S8_RIG deck left 3")
        let switchedBack = try captureWorkspace(workspace, decks: decks)
        XCTAssertEqual(switchedBack[.left]?.bytes, zoomed[.left]?.bytes)
        XCTAssertEqual(switchedBack[.right]?.bytes, zoomed[.right]?.bytes)
        return zoomed
    }

    private struct Replacement {
        let name: String
        let identity: String
        let trackID: String?
    }

    private func assertReplacements(
        in workspace: RigWorkspace, controls: RigControls, replay: inout WaveformCaptureReplay,
        reference: [PanelSide: CapturedRecord]
    ) throws {
        // Reuse the visible title and timing; even a resolved ID cannot inherit proof across loads.
        let replacements = [
            Replacement(name: "ambiguous", identity: "ambiguous", trackID: originalID),
            Replacement(name: "unmatched-stream", identity: "unmatched", trackID: nil),
            Replacement(name: "unproved-new-load", identity: "resolved", trackID: originalID)
        ]
        for (index, replacement) in replacements.enumerated() {
            let now = 5020 + Double(index) * 10
            let generation = UInt64(index + 2)
            var fields: [String: Any] = ["load_generation": generation, "identity": replacement.identity]
            fields["track_id"] = replacement.trackID.map { $0 as Any } ?? NSNull()
            try replay.deliver(recording(generation + 2, at: now, with: fields), at: now)
            let current = replay.read(at: now, in: workspace)
            XCTAssertEqual(current.deckReadings[3]?.loadGeneration, generation)
            let resolvedID = replacement.identity == "resolved" ? replacement.trackID : nil
            XCTAssertEqual(current.deckReadings[3]?.trackID, resolvedID)
            XCTAssertEqual(current.decks[3]?.elapsed, 8)
            XCTAssertNil(workspace.verifiedWaveformRevision(on: .left))
            controls.handle("S8_CONTROL screen_encoder left 2 250")
            let replacementPair = try captureWorkspace(workspace, decks: current.decks)
            XCTAssertEqual(replacementPair[.left]?.bytes, reference[.left]?.bytes, replacement.name)
            XCTAssertEqual(replacementPair[.right]?.bytes, reference[.right]?.bytes, replacement.name)
            try export(replacementPair, named: replacement.name)
        }

        let staleAt = 5040 + RigFeedState.maxObservationAge
        try replay.deliver(rigDeck(7, at: staleAt, deck: 4), at: staleAt)
        let stale = replay.read(at: staleAt, in: workspace)
        XCTAssertEqual(stale.health, "Live", "Only C aged out")
        XCTAssertEqual(stale.decks[3]?.notice, "Deck telemetry stale")
        XCTAssertNil(stale.decks[3]?.elapsed)
        XCTAssertNil(workspace.input(.left, decks: stale.decks).waveform)
        controls.handle("S8_CONTROL screen_encoder left 2 250")
        let stalePair = try captureWorkspace(workspace, decks: stale.decks)
        XCTAssertNotEqual(stalePair[.left]?.bytes, reference[.left]?.bytes)
        XCTAssertEqual(stalePair[.right]?.bytes, reference[.right]?.bytes)
        try export(stalePair, named: "stale")
    }

    func testVerifiedDeckDUsesCurrentTimingAfterSeekLoopPauseAndReconnect() throws {
        let workspace = try seamWorkspace().workspace
        let controls = attach(workspace)
        var replay = try startSeamReplay()
        let baseline = try replay.capture(at: 5020, in: workspace)
        controls.handle("S8_CONTROL screen_encoder right 4 250")
        controls.handle("S8_CONTROL screen_encoder right 4 250")
        var prior = try replay.capture(at: 5020, in: workspace)
        XCTAssertEqual(prior[.left]?.bytes, baseline[.left]?.bytes)
        XCTAssertNotEqual(prior[.right]?.bytes, baseline[.right]?.bytes)

        // At 4 seconds per lane, column 300 observes a point about half a second ahead.
        let tallPeak = [false, true, true, true, false]
        for (index, sample) in WaveformTransportSample.sequence.enumerated() {
            let now = 5030 + Double(index) * 10
            try deliverSeam(sample, sequence: UInt64(index + 4), at: now, deck: 4, in: &replay)
            let pair = try replay.capture(at: now, in: workspace)
            let panel = try XCTUnwrap(pair[.right]?.bitmap)
            XCTAssertEqual(panel.pixel(column: 300, row: 116) == seamTint, tallPeak[index], sample.transition)
            assertCenteredPlayhead(panel)
            XCTAssertEqual(pair[.left]?.bytes, baseline[.left]?.bytes, sample.transition)
            XCTAssertNotEqual(pair[.right]?.bytes, prior[.right]?.bytes, sample.transition)
            try export(pair, named: "\(index + 1)-\(sample.transition)", series: "waveform-d-transport")
            prior = pair
        }
        try assertReconnectRevokesDeckD(in: workspace, controls: controls, replay: &replay, prior: prior)
    }

    private func assertReconnectRevokesDeckD(
        in workspace: RigWorkspace, controls: RigControls, replay: inout WaveformCaptureReplay,
        prior: [PanelSide: CapturedRecord]
    ) throws {
        replay.reset(RigFeedState())
        let ended = replay.read(at: 5080, in: workspace)
        XCTAssertNil(workspace.input(.right, decks: ended.decks).waveform)
        controls.handle("S8_CONTROL screen_encoder right 4 250")
        let offline = try captureWorkspace(workspace, decks: ended.decks)
        XCTAssertNotEqual(offline[.right]?.bytes, prior[.right]?.bytes)

        replay.reset(RigFeedState(phase: .open, requestedAt: 5090, openedAt: 5100))
        try replay.deliver(rigSource(1, at: 5100, session: otherRigSession), at: 5100)
        let fields: [String: Any] = [
            "time": 16, "state": "paused", "playing": false, "session_id": otherRigSession,
            "track_id": WaveformSeamFixture.track(4)
        ]
        try replay.deliver(recording(2, at: 5110, deck: 4, with: fields), at: 5110)
        let reconnected = replay.read(at: 5110, in: workspace)
        XCTAssertEqual(reconnected.decks[4]?.elapsed, 16)
        XCTAssertNil(workspace.verifiedWaveformRevision(on: .right))
        var expected = workspace.input(.right, decks: reconnected.decks)
        expected.waveform = RigWaveformPresentation(
            deck: expected.deck, sessionID: nil, generation: nil, trackID: nil, cache: nil, zoom: 8
        )
        controls.handle("S8_CONTROL screen_encoder right 4 -500")
        let current = try captureWorkspace(workspace, decks: reconnected.decks)
        let timingOnly = try capture((workspace.input(.left, decks: reconnected.decks), expected))
        XCTAssertEqual(current[.right]?.bytes, timingOnly[.right]?.bytes)
        XCTAssertNotEqual(current[.right]?.bytes, prior[.right]?.bytes)
    }
}

extension WorkspaceCaptureWaveformTests {
    func testPairedVerifiedRecordingsScrollAcrossStrideSeamsAfterHiddenMotion() throws {
        let workspace = try seamWorkspace().workspace
        let controls = attach(workspace)
        var replay = try startSeamReplay()
        let initial = try replay.capture(at: 5020, in: workspace)
        // Both seams sit at panel x=202 after scaling the waveform into the page's main region.
        // Probe either side of each seam in the record, without using the renderer as an oracle.
        try assertDetail(initial, on: .left, absentAt: 200, presentAt: 204)
        try assertDetail(initial, on: .right, absentAt: 204, presentAt: 200)
        try export(initial, named: "1-initial", series: "waveform-c-d-scroll")

        controls.handle("S8_CONTROL screen_encoder left 2 500")
        let zoomed = try replay.capture(at: 5020, in: workspace)
        // C's 4-second window relocates its seam to panel x=164; D stays paused with its own span.
        try assertDetail(zoomed, on: .left, absentAt: 162, presentAt: 166)
        XCTAssertEqual(zoomed[.right]?.bytes, initial[.right]?.bytes)
        try export(zoomed, named: "2-zoomed", series: "waveform-c-d-scroll")

        workspace.handle("S8_RIG deck left 1")
        workspace.handle("S8_RIG deck right 2")
        let hiddenMotion = WaveformTransportSample(transition: "motion", elapsed: 6, playing: true)
        try deliverSeam(hiddenMotion, sequence: 4, at: 5030, deck: 3, in: &replay)
        _ = replay.read(at: 5030, in: workspace)
        workspace.handle("S8_RIG deck left 3")
        workspace.handle("S8_RIG deck right 4")
        let restored = try replay.capture(at: 5030, in: workspace)
        // At 6 seconds the window spans 4…8 s. The seam has moved to the left edge,
        // so the region that was quiet at 5 seconds must now contain tall peaks.
        let moving = try XCTUnwrap(restored[.left]?.bitmap)
        XCTAssertEqual(moving.pixel(column: 162, row: 116), seamTint)
        XCTAssertEqual(moving.pixel(column: 255, row: 116), seamTint)
        assertCenteredPlayhead(moving)
        XCTAssertEqual(restored[.right]?.bytes, initial[.right]?.bytes)
        try export(restored, named: "3-restored-after-motion", series: "waveform-c-d-scroll")

        // At 4 seconds, the decoded audio's extra 40 ms would cover panel column 242.
        controls.handle("S8_CONTROL screen_encoder right 4 500")
        let end = WaveformTransportSample(transition: "playback", elapsed: 15.96, playing: false)
        let staleAt = 5030 + RigFeedState.maxObservationAge
        try deliverSeam(end, sequence: 5, at: staleAt, deck: 4, duration: 15.96, in: &replay)
        let ended = try replay.capture(at: staleAt, in: workspace)
        let deckD = try XCTUnwrap(ended[.right]?.bitmap)
        XCTAssertEqual(deckD.pixel(column: 180, row: 129), seamTint)
        XCTAssertEqual(deckD.pixel(column: 242, row: 129), Pixel(red: 8, green: 8, blue: 8),
                       "Only background beyond the deck's end")
        XCTAssertNotEqual(ended[.left]?.bitmap.pixel(column: 255, row: 116), seamTint)
        try export(ended, named: "4-deck-d-end", series: "waveform-c-d-scroll")
    }

    func testConflictingOverlapWithdrawsVerifiedPeaksFromThePairedOutput() throws {
        let fixture = try seamWorkspace()
        let replay = try startSeamReplay()
        let verified = try replay.capture(at: 5020, in: fixture.workspace)
        let readings = [3, 4].map { deck in
            verifiedReading(deck: deck, trackID: WaveformSeamFixture.track(deck))
        }
        let revision = fixture.cache.latest(for: readings[0]).revision

        // A conflict in C invalidates the entire manifest, including the otherwise valid D binding.
        try WaveformSeamFixture.writeManifest(fixture.manifest, conflictingTile: true)
        awaitProof("Conflicting manifest revoked on both decks") { [cache = fixture.cache] in
            readings.allSatisfy { reading in
                let current = cache.latest(for: reading)
                return current.revision != revision && current.tiles.isEmpty
            }
        }
        let withdrawn = try replay.capture(at: 5020, in: fixture.workspace)
        for side in [PanelSide.left, .right] {
            let before = try XCTUnwrap(verified[side]?.bitmap)
            let after = try XCTUnwrap(withdrawn[side]?.bitmap)
            // Use the lane's center so even D's shorter peaks are sampled before withdrawal.
            XCTAssertEqual(before.pixel(column: 220, row: 129), seamTint)
            XCTAssertNotEqual(after.pixel(column: 220, row: 129), seamTint)
            XCTAssertEqual(after.pixel(column: 100, row: 190), seamTint, "Measured progress survives on \(side)")
        }
    }

    func testProofArrivalRefreshesAnUnchangedReadoutWithoutReplayingTurns() throws {
        let staged = try makeProofManifest()
        let active = staged.deletingLastPathComponent().appendingPathComponent("active.json")
        let cache = LiveWaveformProofCache(url: active)
        let workspace = try makeWorkspace(cache: cache)
        workspace.close(.right)
        let controls = attach(workspace)
        var replay = WaveformCaptureReplay()
        try replay.deliver(rigSource(1, at: 5000), at: 5000)
        try replay.deliver(recording(2, at: 5010), at: 5010)
        let sample = replay.read(at: 5010, in: workspace)
        let unverified = try captureWorkspace(workspace, decks: sample.decks)
        controls.handle("S8_CONTROL screen_encoder left 2 250")
        XCTAssertNil(workspace.verifiedWaveformRevision(on: .left))

        try FileManager.default.moveItem(at: staged, to: active)
        let reading = verifiedReading()
        let tile = try loadVerifiedTile(cache, reading: reading)
        var invalidated = false
        let updates = workspace.objectWillChange.sink { invalidated = true }
        defer { updates.cancel() }
        XCTAssertEqual(replay.read(at: 5010, in: workspace), sample)
        XCTAssertTrue(invalidated, "The preview must redraw without newer deck telemetry")
        XCTAssertNotNil(workspace.verifiedWaveformRevision(on: .left))
        let verified = try captureWorkspace(workspace, decks: sample.decks)
        XCTAssertNotEqual(verified[.left]?.bytes, unverified[.left]?.bytes)
        XCTAssertEqual(verified[.right]?.bytes, unverified[.right]?.bytes)
        try assertWaveform(workspace.input(.left, decks: sample.decks), reading: reading, tile: tile, zoom: 8)
        try assertZoomLimits(in: workspace, decks: sample.decks, reading: reading, tile: tile)
    }

    private func assertZoomLimits(
        in workspace: RigWorkspace, decks: [Int: DeckSnapshot], reading: LiveWaveformReading, tile: WaveformTile
    ) throws {
        workspace.turnWaveform(Int.max, on: .left)
        let closest = workspace.input(.left, decks: decks)
        try assertWaveform(closest, reading: reading, tile: tile, zoom: 0.25)
        workspace.zoomWaveform(-1, on: .left)
        try assertWaveform(workspace.input(.left, decks: decks), reading: reading, tile: tile,
                           zoom: 0.25 * exp2(0.25))

        workspace.turnWaveform(Int.min, on: .left)
        try assertWaveform(workspace.input(.left, decks: decks), reading: reading, tile: tile, zoom: 120)
    }
}
