import Combine
@testable import DJRig
import Foundation
@testable import S8Views
import XCTest

/// Uses a temporary proof manifest, synthetic deck-state frames, and the real panel record pipe.
@MainActor
final class WorkspaceCaptureWaveformTests: XCTestCase {
    private let originalID = "fixture-verified-recording"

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
        let cache = try makeProofCache()
        let tile = try loadVerifiedTile(cache, reading: verifiedReading(deck: 4))
        let workspace = try makeWorkspace(cache: cache)
        workspace.close(.right)
        let controls = attach(workspace)
        var replay = WaveformCaptureReplay()
        try replay.deliver(rigSource(1, at: 5000), at: 5000)
        try replay.deliver(recording(2, at: 5010, deck: 3), at: 5010)
        try replay.deliver(recording(3, at: 5020, deck: 4), at: 5020)
        let start = replay.read(at: 5020, in: workspace)
        let baseline = try captureWorkspace(workspace, decks: start.decks)
        controls.handle("S8_CONTROL screen_encoder right 4 250")
        controls.handle("S8_CONTROL screen_encoder right 4 250")
        var prior = try captureWorkspace(workspace, decks: start.decks)
        XCTAssertEqual(prior[.left]?.bytes, baseline[.left]?.bytes)
        XCTAssertNotEqual(prior[.right]?.bytes, baseline[.right]?.bytes)

        for (index, sample) in WaveformTransportSample.sequence.enumerated() {
            let now = 5030 + Double(index) * 10
            try replay.deliver(recording(UInt64(index + 4), at: now, deck: 4, with: sample.fields), at: now)
            let current = replay.read(at: now, in: workspace)
            let input = workspace.input(.right, decks: current.decks)
            try assertWaveform(
                input, reading: verifiedReading(deck: 4, elapsed: sample.elapsed, playing: sample.playing),
                tile: tile, zoom: 4
            )
            let pair = try captureWorkspace(workspace, decks: current.decks)
            XCTAssertEqual(pair[.left]?.bytes, baseline[.left]?.bytes, sample.transition)
            XCTAssertNotEqual(pair[.right]?.bytes, prior[.right]?.bytes, sample.transition)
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
            "time": 16, "state": "paused", "playing": false, "session_id": otherRigSession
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

// MARK: - Workspace and analysis fixtures

extension WorkspaceCaptureWaveformTests {
    private func attach(_ workspace: RigWorkspace) -> RigControls {
        let controls = RigControls()
        controls.active = {
            RigControlsConfig(bindings: [
                RigBinding(control: "left.encoder.2", scope: .page, match: "deck", native: RigBinding.pageParameter),
                RigBinding(control: "right.encoder.4", scope: .page, match: "deck", native: RigBinding.pageParameter)
            ])
        }
        controls.attach(workspace: workspace)
        return controls
    }

    private func makeWorkspace(cache: LiveWaveformProofCache) throws -> RigWorkspace {
        let suite = "WorkspaceCaptureWaveformTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        let tracks = (0 ..< 3).map { index in
            BrowserTrack(id: "browse-\(index)", title: "Synthetic selection \(index)",
                         artist: "Fixture artist", genre: "House", bpm: nil, key: nil)
        }
        let catalog = RigCatalog(tracks: RigCatalog.entries(tracks), playlists: [], history: [], historyMissing: 0)
        let queues = RigQueues()
        let workspace = RigWorkspace(
            defaults: defaults, left: RigBrowser(queues: queues, linked: nil, loader: { catalog }),
            right: RigBrowser(queues: queues, linked: nil, loader: { catalog }), waveforms: RigWaveforms(cache: cache)
        )
        workspace.handle("S8_RIG deck left 3")
        workspace.handle("S8_RIG deck right 4")
        workspace.layoutDocument.layout.deckMode = .waveform
        workspace.browseRoute = .right
        XCTAssertTrue(workspace.overlay(.browser, on: .right))
        return workspace
    }

    private func selectedTrack(_ input: RigPageInput) throws -> String {
        XCTAssertEqual(input.page, .browser)
        XCTAssertEqual(input.deck.deck, 4)
        let list = try XCTUnwrap(input.list)
        let selection = try XCTUnwrap(list.selection)
        return try XCTUnwrap(list.rows.indices.contains(selection) ? list.rows[selection].id : nil)
    }

    private func assertWaveform(
        _ input: RigPageInput, reading: LiveWaveformReading, tile: WaveformTile, zoom: Double
    ) throws {
        let rendered = try XCTUnwrap(input.waveform).render()
        XCTAssertTrue(rendered == WaveformPanel.render(reading, verified: [tile], zoomSeconds: zoom),
                      "Expected the verified recording at \(zoom) seconds")
    }

    private func captureWithoutProof(
        _ workspace: RigWorkspace, decks: [Int: DeckSnapshot]
    ) throws -> [PanelSide: CapturedRecord] {
        var left = workspace.input(.left, decks: decks)
        left.waveform = RigWaveformPresentation(
            deck: left.deck, sessionID: nil, generation: nil, trackID: nil, cache: nil, zoom: 8
        )
        return try capture((left, workspace.input(.right, decks: decks)))
    }

    private func export(_ records: [PanelSide: CapturedRecord], named name: String) throws {
        let path = ProcessInfo.processInfo.environment["RIG_WORKSPACE_CAPTURE"]?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !path.isEmpty else { return }
        let folder = URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for side in [PanelSide.left, .right] {
            let record = try XCTUnwrap(records[side])
            let url = folder.appendingPathComponent("waveform-c-browser-d-\(name)-\(side.workspaceName).png")
            XCTAssertTrue(record.bitmap.writePNG(to: url), "Could not write \(url.path)")
        }
    }

    private func verifiedReading(deck: Int = 3, elapsed: Double = 8, playing: Bool = true) -> LiveWaveformReading {
        LiveWaveformReading(
            snapshot: WaveformSnapshot(liveDeck: deck, state: playing ? .playing : .paused,
                                       time: elapsed, duration: 16),
            resolvedKey: WaveformProofKey(deck: deck, sessionID: rigSession, generation: 1, trackID: originalID)
        )
    }

    private func recording(
        _ sequence: UInt64, at now: Double, deck: Int = 3, with overrides: [String: Any] = [:]
    ) -> [String: Any] {
        let fields: [String: Any] = [
            "duration": 16, "title": "Synthetic recording", "identity": "resolved", "track_id": originalID
        ]
        return rigDeck(sequence, at: now, deck: deck, elapsed: 8, with: fields.merging(overrides) { _, preferred in
            preferred
        })
    }

    private func makeProofCache() throws -> LiveWaveformProofCache {
        try LiveWaveformProofCache(url: makeProofManifest())
    }

    private func makeProofManifest() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        let digest = String(repeating: "ab", count: 32)
        let tileName = "tile.json"
        let bindings: [[String: Any]] = [3, 4].map { deck in
            [
                "session_id": rigSession, "deck": deck, "load_generation": 1,
                "track_id": originalID, "recording_id": originalID, "digest": digest,
                "deck_duration_seconds": 16, "origin_seconds": 0, "tiles": [tileName]
            ]
        }
        let overview = (0 ..< 480).map { index in index < 240 ? [-26000, 26000] : [-9000, 9000] }
        let detail: [Any] = (0 ..< 480).map { index -> Any in
            guard index < 64 else { return NSNull() }
            return index < 32 ? [-26000, 26000] : [-9000, 9000]
        }
        let tile: [String: Any] = [
            "version": 1, "session_id": rigSession, "generation": 1, "recording_id": originalID,
            "digest": digest, "status": "available", "sample_rate": 1024, "frame_count": 16384,
            "overview": overview, "zoom": ["origin_frame": 0, "stride_frames": 256, "extrema": detail]
        ]
        try JSONSerialization.data(withJSONObject: tile).write(to: directory.appendingPathComponent(tileName))
        let manifest = directory.appendingPathComponent("proof.json")
        try JSONSerialization.data(withJSONObject: ["version": 1, "bindings": bindings]).write(to: manifest)
        return manifest
    }

    private func loadVerifiedTile(
        _ cache: LiveWaveformProofCache, reading: LiveWaveformReading
    ) throws -> WaveformTile {
        let ready = XCTestExpectation(description: "Verified waveform proof loaded")
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "test.workspace.waveform.proof"))
        timer.schedule(deadline: .now(), repeating: .milliseconds(10))
        timer.setEventHandler {
            guard !cache.latest(for: reading).tiles.isEmpty else { return }
            timer.cancel()
            ready.fulfill()
        }
        timer.resume()
        defer { timer.cancel() }
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 3), .completed)
        return try XCTUnwrap(cache.latest(for: reading).tiles.first)
    }
}
