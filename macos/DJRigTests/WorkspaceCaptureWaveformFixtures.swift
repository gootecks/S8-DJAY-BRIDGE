@testable import DJRig
import Foundation
@testable import S8Views
import XCTest

extension WorkspaceCaptureWaveformTests {
    func attach(_ workspace: RigWorkspace) -> RigControls {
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

    func makeWorkspace(cache: LiveWaveformProofCache) throws -> RigWorkspace {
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

    func selectedTrack(_ input: RigPageInput) throws -> String {
        XCTAssertEqual(input.page, .browser)
        XCTAssertEqual(input.deck.deck, 4)
        let list = try XCTUnwrap(input.list)
        let selection = try XCTUnwrap(list.selection)
        return try XCTUnwrap(list.rows.indices.contains(selection) ? list.rows[selection].id : nil)
    }

    func assertWaveform(
        _ input: RigPageInput, reading: LiveWaveformReading, tile: WaveformTile, zoom: Double
    ) throws {
        let rendered = try XCTUnwrap(input.waveform).render()
        XCTAssertTrue(rendered == WaveformPanel.render(reading, verified: [tile], zoomSeconds: zoom),
                      "Expected the verified recording at \(zoom) seconds")
    }

    func captureWithoutProof(
        _ workspace: RigWorkspace, decks: [Int: DeckSnapshot]
    ) throws -> [PanelSide: CapturedRecord] {
        var left = workspace.input(.left, decks: decks)
        left.waveform = RigWaveformPresentation(
            deck: left.deck, sessionID: nil, generation: nil, trackID: nil, cache: nil, zoom: 8
        )
        return try capture((left, workspace.input(.right, decks: decks)))
    }

    func export(
        _ records: [PanelSide: CapturedRecord], named name: String, series: String = "waveform-c-browser-d"
    ) throws {
        let path = ProcessInfo.processInfo.environment["RIG_WORKSPACE_CAPTURE"]?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !path.isEmpty else { return }
        let folder = URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for side in [PanelSide.left, .right] {
            let record = try XCTUnwrap(records[side])
            let url = folder.appendingPathComponent("\(series)-\(name)-\(side.workspaceName).png")
            XCTAssertTrue(record.bitmap.writePNG(to: url), "Could not write \(url.path)")
        }
    }

    var seamTint: Pixel {
        Pixel(red: 41, green: 211, blue: 198)
    }

    func assertDetail(
        _ pair: [PanelSide: CapturedRecord], on side: PanelSide, absentAt low: Int, presentAt high: Int
    ) throws {
        let bitmap = try XCTUnwrap(pair[side]?.bitmap)
        XCTAssertNotEqual(bitmap.pixel(column: low, row: 116), seamTint)
        XCTAssertEqual(bitmap.pixel(column: high, row: 116), seamTint)
        assertCenteredPlayhead(bitmap)
    }

    func assertCenteredPlayhead(_ bitmap: Bitmap, file: StaticString = #filePath, line: UInt = #line) {
        // Above the fixture's tallest peak, the composed two-pixel cursor blends into
        // the empty lane on either side of x=240. Check the RGB565 blend, not source white.
        let blended = Pixel(red: 173, green: 174, blue: 181)
        XCTAssertEqual(bitmap.pixel(column: 239, row: 96), blended, file: file, line: line)
        XCTAssertNotEqual(bitmap.pixel(column: 238, row: 96), blended, file: file, line: line)
        XCTAssertNotEqual(bitmap.pixel(column: 241, row: 96), blended, file: file, line: line)
    }

    struct SeamWorkspace {
        let workspace: RigWorkspace
        let cache: LiveWaveformProofCache
        let manifest: URL
    }

    func seamWorkspace() throws -> SeamWorkspace {
        let manifest = try proofDirectory().appendingPathComponent("proof.json")
        try WaveformSeamFixture.writeManifest(manifest)
        let cache = LiveWaveformProofCache(url: manifest)
        let deckC = verifiedReading(trackID: WaveformSeamFixture.track(3))
        let deckD = verifiedReading(deck: 4, trackID: WaveformSeamFixture.track(4))
        awaitProof("Both recording bindings loaded") {
            cache.latest(for: deckC).tiles.count == 3 && cache.latest(for: deckD).tiles.count == 3
        }
        let workspace = try makeWorkspace(cache: cache)
        // The pixel probes target the composed standard layout, not the 480×272 waveform image.
        workspace.layoutDocument.layout = .standard
        workspace.layoutDocument.layout.deckMode = .waveform
        workspace.close(.right)
        return SeamWorkspace(workspace: workspace, cache: cache, manifest: manifest)
    }

    func startSeamReplay() throws -> WaveformCaptureReplay {
        var replay = WaveformCaptureReplay()
        try replay.deliver(rigSource(1, at: 5000), at: 5000)
        try deliverSeam(.moving, sequence: 2, at: 5010, deck: 3, in: &replay)
        try deliverSeam(.parked, sequence: 3, at: 5020, deck: 4, in: &replay)
        return replay
    }

    func deliverSeam(
        _ sample: WaveformTransportSample, sequence: UInt64, at now: Double, deck: Int, duration: Double = 16,
        in replay: inout WaveformCaptureReplay
    ) throws {
        var fields = sample.fields
        fields["track_id"] = WaveformSeamFixture.track(deck)
        fields["duration"] = duration
        try replay.deliver(recording(sequence, at: now, deck: deck, with: fields), at: now)
    }

    func verifiedReading(
        deck: Int = 3, elapsed: Double = 8, playing: Bool = true, trackID: String? = nil
    ) -> LiveWaveformReading {
        let key = WaveformProofKey(deck: deck, sessionID: rigSession, generation: 1, trackID: trackID ?? originalID)
        return LiveWaveformReading(
            snapshot: WaveformSnapshot(liveDeck: deck, state: playing ? .playing : .paused,
                                       time: elapsed, duration: 16),
            resolvedKey: key
        )
    }

    func recording(
        _ sequence: UInt64, at now: Double, deck: Int = 3, with overrides: [String: Any] = [:]
    ) -> [String: Any] {
        let fields: [String: Any] = [
            "duration": 16, "title": "Synthetic recording", "identity": "resolved", "track_id": originalID
        ]
        return rigDeck(sequence, at: now, deck: deck, elapsed: 8, with: fields.merging(overrides) { _, preferred in
            preferred
        })
    }

    func makeProofCache() throws -> LiveWaveformProofCache {
        try LiveWaveformProofCache(url: makeProofManifest())
    }

    private func proofDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return directory
    }

    func makeProofManifest() throws -> URL {
        let directory = try proofDirectory()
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

    func loadVerifiedTile(
        _ cache: LiveWaveformProofCache, reading: LiveWaveformReading
    ) throws -> WaveformTile {
        awaitProof("Verified waveform proof loaded") { !cache.latest(for: reading).tiles.isEmpty }
        return try XCTUnwrap(cache.latest(for: reading).tiles.first)
    }

    func awaitProof(_ description: String, until condition: @escaping @Sendable () -> Bool) {
        let ready = XCTestExpectation(description: description)
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "test.workspace.waveform.proof"))
        timer.schedule(deadline: .now(), repeating: .milliseconds(10))
        timer.setEventHandler {
            guard condition() else { return }
            timer.cancel()
            ready.fulfill()
        }
        timer.resume()
        defer { timer.cancel() }
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 3), .completed, description)
    }
}
