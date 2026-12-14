@testable import DJRig
import Foundation
@testable import S8Views
import XCTest

/// Uses a temporary proof manifest, synthetic deck-state frames, and the real panel record pipe.
@MainActor
final class WorkspaceCaptureWaveformTests: XCTestCase {
    func testVerifiedDeckCZoomAndDeckDBrowserStayIndependentAfterReplacement() async throws {
        let cache = try makeProofCache()
        let reading = verifiedReading
        let tile = try loadVerifiedTile(cache, reading: reading)
        let workspace = try makeWorkspace(cache: cache)
        await workspace.right.settle()

        var replay = WaveformCaptureReplay()
        try replay.deliver(rigSource(1, at: 5000), at: 5000)
        try replay.deliver(rigDeck(2, at: 5005, deck: 4), at: 5005)
        try replay.deliver(recording(3, at: 5010, generation: 1, identity: "resolved", trackID: originalID), at: 5010)
        let original = replay.read(at: 5010, in: workspace)
        XCTAssertEqual(original.deckReadings[3]?.trackID, originalID)
        let zoomed = try captureBrowsingAndZoom(workspace, original: original, reading: reading, tile: tile)
        let timingOnly = try captureWithoutProof(workspace, decks: original.decks)
        XCTAssertNotEqual(zoomed[.left]?.bytes, timingOnly[.left]?.bytes, "Verified peaks must reach the record pipe")
        XCTAssertEqual(zoomed[.right]?.bytes, timingOnly[.right]?.bytes)

        try assertReplacements(in: workspace, replay: &replay, reference: timingOnly)
        XCTAssertEqual(cache.latest(for: reading).tiles.count, 1, "The old proof was retained, not deleted")
    }

    private func captureBrowsingAndZoom(
        _ workspace: RigWorkspace, original: RigReadout, reading: LiveWaveformReading, tile: WaveformTile
    ) throws -> [PanelSide: CapturedRecord] {
        let decks = original.decks
        let initial = try captureWorkspace(workspace, decks: decks)
        let deck = workspace.input(.left, decks: decks)
        XCTAssertEqual(deck.page, .deck)
        XCTAssertEqual(deck.deck.deck, 3)
        try assertWaveform(deck, reading: reading, tile: tile, zoom: 8)
        XCTAssertEqual(try selectedTrack(workspace.input(.right, decks: decks)), "browse-0")

        workspace.handle("S8_RIG browse right 1")
        let browsing = try captureWorkspace(workspace, decks: decks)
        XCTAssertEqual(try selectedTrack(workspace.input(.right, decks: decks)), "browse-1")
        XCTAssertEqual(browsing[.left]?.bytes, initial[.left]?.bytes)
        XCTAssertNotEqual(browsing[.right]?.bytes, initial[.right]?.bytes)
        try export(browsing, named: "verified")

        RigControls.run(RigBinding.pageParameter, delta: 4, on: .left, workspace: workspace)
        let zoomed = try captureWorkspace(workspace, decks: decks)
        try assertWaveform(workspace.input(.left, decks: decks), reading: reading, tile: tile, zoom: 4)
        XCTAssertNotEqual(zoomed[.left]?.bytes, browsing[.left]?.bytes)
        XCTAssertEqual(zoomed[.right]?.bytes, browsing[.right]?.bytes)
        try export(zoomed, named: "zoomed")
        return zoomed
    }

    private struct Replacement {
        let name: String
        let identity: String
        let trackID: String?
    }

    private func assertReplacements(
        in workspace: RigWorkspace, replay: inout WaveformCaptureReplay, reference: [PanelSide: CapturedRecord]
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
            try replay.deliver(recording(
                generation + 2, at: now, generation: generation, identity: replacement.identity,
                trackID: replacement.trackID
            ), at: now)
            let current = replay.read(at: now, in: workspace)
            XCTAssertEqual(current.deckReadings[3]?.loadGeneration, generation)
            let resolvedID = replacement.identity == "resolved" ? replacement.trackID : nil
            XCTAssertEqual(current.deckReadings[3]?.trackID, resolvedID)
            XCTAssertEqual(current.decks[3]?.elapsed, 8)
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
        let stalePair = try captureWorkspace(workspace, decks: stale.decks)
        XCTAssertNotEqual(stalePair[.left]?.bytes, reference[.left]?.bytes)
        XCTAssertEqual(stalePair[.right]?.bytes, reference[.right]?.bytes)
        try export(stalePair, named: "stale")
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
            deck: left.deck, sessionID: nil, generation: nil, trackID: nil, cache: nil, zoom: 4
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

    private let originalID = "fixture-verified-recording"

    private var verifiedReading: LiveWaveformReading {
        LiveWaveformReading(
            snapshot: WaveformSnapshot(liveDeck: 3, state: .playing, time: 8, duration: 16),
            resolvedKey: WaveformProofKey(deck: 3, sessionID: rigSession, generation: 1, trackID: originalID)
        )
    }

    private func recording(
        _ sequence: UInt64, at now: Double, generation: UInt64, identity: String, trackID: String?
    ) -> [String: Any] {
        var fields: [String: Any] = [
            "duration": 16, "load_generation": generation, "title": "Synthetic recording", "identity": identity
        ]
        fields["track_id"] = trackID
        return rigDeck(sequence, at: now, elapsed: 8, with: fields)
    }

    private func makeProofCache() throws -> LiveWaveformProofCache {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        let digest = String(repeating: "ab", count: 32)
        let tileName = "tile.json"
        let binding: [String: Any] = [
            "session_id": rigSession, "deck": 3, "load_generation": 1,
            "track_id": originalID, "recording_id": originalID, "digest": digest,
            "deck_duration_seconds": 16, "origin_seconds": 0, "tiles": [tileName]
        ]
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
        try JSONSerialization.data(withJSONObject: ["version": 1, "bindings": [binding]]).write(to: manifest)
        return LiveWaveformProofCache(url: manifest)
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

private struct WaveformCaptureReplay {
    private var feed = RigFeedState(phase: .open)
    private let decoder = HubFrame.makeDecoder()

    mutating func deliver(_ payload: [String: Any], at now: Double) throws {
        let data = try JSONSerialization.data(withJSONObject: payload)
        try feed.receive(decoder.decode(HubFrame.self, from: data), at: now)
    }

    @MainActor
    func read(at now: Double, in workspace: RigWorkspace) -> RigReadout {
        let readout = feed.snapshot(at: now)
        workspace.observe(readout)
        return readout
    }
}
