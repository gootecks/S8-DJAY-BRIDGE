@testable import S8Views
import XCTest

final class WaveformPanelTests: XCTestCase {
    private let digest = String(repeating: "f", count: 64)
    private let waveform = Pixel(red: 41, green: 211, blue: 198)
    private let playhead = Pixel(red: 247, green: 243, blue: 255)

    func testReplayFollowsExplicitPositionsAndPadsTrackEdges() throws {
        let opening = time(elapsed: 0)
        let afterSeek = time(elapsed: 6, state: "playing")
        let paused = time(elapsed: 6)
        let loopWrap = time(elapsed: 2, state: "playing")
        let zoom = time(elapsed: 2, state: "playing", zoomSeconds: 2)
        let otherDeck = time(elapsed: 8, deck: 4)
        let end = time(elapsed: 16)
        let input = try WaveformSnapshot.decode(JSONSerialization.data(withJSONObject: [
            opening, afterSeek, paused, loopWrap, zoom, otherDeck, end
        ]))
        let tiles = try [tile()]
        let frames = try input.snapshots.map { try panel($0, tiles: tiles) }

        let startPadding = frames[0].pixel(column: 50, row: 129)
        XCTAssertNotEqual(startPadding, waveform)
        XCTAssertEqual(frames[0].pixel(column: 420, row: 129), waveform)
        XCTAssertEqual(frames[1].pixel(column: 184, row: 129), waveform)
        XCTAssertEqual(frames[1].pixel(column: 184, row: 129), frames[2].pixel(column: 184, row: 129))
        XCTAssertEqual(frames[3].pixel(column: 50, row: 129), startPadding)
        XCTAssertEqual(frames[4].pixel(column: 50, row: 129), waveform)
        XCTAssertEqual(frames[6].pixel(column: 50, row: 129), waveform)
        XCTAssertEqual(frames[6].pixel(column: 420, row: 129), startPadding)
        for frame in frames {
            XCTAssertEqual(frame.pixel(column: 240, row: 115), playhead)
        }
        XCTAssertEqual(input.snapshots[4].side, .left)
        XCTAssertEqual(input.snapshots[5].side, .right)
        XCTAssertEqual(input.snapshots[6].side, .left)
        XCTAssertEqual(frames[6].pixel(column: 467, row: 219), playhead)
    }

    func testOnlyCurrentIndependentlyVerifiedRecordingGetsPeaks() throws {
        let tile = try tile()
        let verified = try panel(snapshot(time()), tiles: [tile])
        XCTAssertEqual(verified.pixel(column: 100, row: 129), waveform)
        let rejected = [
            time(recording: false), time(session: "reconnect"), time(generation: 8), time(recordingId: "different"),
            time(fileDigest: String(repeating: "c", count: 64)), time(duration: 18), time(identity: "ambiguous"),
            time(trackId: "different"), time(duration: nil), time(state: "stale"), time(state: "unknown"),
            time(state: "unloaded")
        ]
        for entry in rejected {
            let current = try snapshot(entry)
            let fallback = try panel(current, tiles: [tile])
            XCTAssertEqual(fallback, try panel(current, tiles: []), "\(entry)")
        }
        let stale = try panel(snapshot(time(state: "stale")), tiles: [tile])
        let timeOnly = try panel(snapshot(time(recording: false)), tiles: [tile])
        XCTAssertNotEqual(stale.pixel(column: 180, row: 230), waveform)
        XCTAssertEqual(timeOnly.pixel(column: 180, row: 230), waveform)
        XCTAssertEqual(timeOnly.pixel(column: 240, row: 215), playhead)
    }

    func testContradictoryReplaySuppressesPeaksForTheAffectedLoad() throws {
        let entries = [
            time(), time(trackId: "different"), time(deck: 4), time(session: "two"), time(generation: 8)
        ]
        let input = try WaveformSnapshot.decode(JSONSerialization.data(withJSONObject: entries))
        let tiles = try [tile(), tile(session: "two"), tile(generation: 8)]
        let frames = try input.snapshots.map { try panel($0, tiles: tiles) }
        for index in 0 ... 1 {
            XCTAssertEqual(frames[index], try panel(input.snapshots[index], tiles: []))
        }
        for index in 2 ... 4 {
            XCTAssertEqual(frames[index].pixel(column: 100, row: 129), waveform)
        }
    }

    func testPartialTileRetainsOverviewButNeverExtendsZoomData() throws {
        let current = try snapshot(time(elapsed: 2))
        let frame = try panel(current, tiles: [tile(origin: 256)])
        XCTAssertEqual(frame.pixel(column: 100, row: 227), waveform)
        XCTAssertNotEqual(frame.pixel(column: 240, row: 115), playhead)
    }

    func testRigWaveformUsesExactCurrentProofAndFollowsTransport() throws {
        try withRigProofCache { _, cache in
            let tint = Pixel(red: 47, green: 210, blue: 198)
            let cursor = Pixel(red: 240, green: 243, blue: 248)
            let playing = rigWave(DeckSnapshot(deck: 3, elapsed: 6, duration: 16, playing: true), cache: cache)
            let paused = rigWave(DeckSnapshot(deck: 3, elapsed: 6, duration: 16), cache: cache)
            let sought = rigWave(DeckSnapshot(deck: 3, elapsed: 14, duration: 16), cache: cache)
            let wrappedDeck = DeckSnapshot(deck: 3, elapsed: 2, duration: 16, playing: true)
            let wrapped = rigWave(wrappedDeck, cache: cache)
            let zoomed = RigWaveformPresentation(
                deck: wrappedDeck, sessionID: testSession, generation: 7, trackID: "a-file", cache: cache, zoom: 2
            )

            XCTAssertNotEqual(playing, paused)
            XCTAssertEqual(playing.render().pixel(column: 50, row: 129), tint)
            XCTAssertEqual(paused.render().pixel(column: 50, row: 129), tint)
            XCTAssertNotEqual(sought.render().pixel(column: 430, row: 129), tint)
            XCTAssertNotEqual(wrapped.render().pixel(column: 50, row: 129), tint)
            XCTAssertEqual(zoomed.render().pixel(column: 50, row: 129), tint)
            for frame in [playing, paused, sought, wrapped, zoomed] {
                XCTAssertEqual(frame.render().pixel(column: 240, row: 115), cursor)
            }
            assertRigRejectsMismatches(cache)
        }
    }

    func testRigFallbackDoesNotShowStaleTransportOrUseUnprovedAnalysis() {
        let analysis = DeckSnapshot.Analysis(amplitude: [255, 255], amplitudeRate: 1)
        let fixture = DeckSnapshot(deck: 3, title: "Old title", elapsed: 1, analysis: analysis)
        let timingOnly = rigWave(DeckSnapshot(deck: 3, elapsed: 1)).render()
        XCTAssertEqual(rigWave(fixture).render(), timingOnly)
        let inferred = DeckSnapshot(deck: 3, elapsed: 1, playbackInferred: true)
        XCTAssertNotEqual(rigWave(inferred).render(), timingOnly)
        let stale = DeckSnapshot(
            deck: 3, title: "Old title", elapsed: 1, duration: 2, playbackInferred: true,
            notice: "Deck telemetry stale", analysis: analysis
        )
        let blankStale = DeckSnapshot(deck: 3, notice: "Deck telemetry stale")
        XCTAssertEqual(rigWave(stale).render(), rigWave(blankStale).render())
        XCTAssertNotEqual(rigWave(stale).render(), rigWave(DeckSnapshot(deck: 3), generation: nil).render())
    }

    func testRigPresentationCapturesRevisionAndTilesTogether() throws {
        try withRigProofCache { manifest, cache in
            let current = DeckSnapshot(deck: 3, elapsed: 8, duration: 16)
            let before = rigWave(current, cache: cache)
            let peaks = before.render()
            try FileManager.default.removeItem(at: manifest)
            let reading = rigProofReading()
            awaitCondition("proof withdrawn") { cache.latest(for: reading).tiles.isEmpty }

            let withdrawn = rigWave(current, cache: cache)
            XCTAssertNotEqual(withdrawn, before)
            XCTAssertEqual(withdrawn.render(), rigWave(current).render())
            XCTAssertEqual(before.render(), peaks)

            try writeRigManifest(manifest)
            awaitCondition("same tiles republished") { !cache.latest(for: reading).tiles.isEmpty }
            let restored = rigWave(current, cache: cache)
            XCTAssertEqual(restored.render(), peaks)
            XCTAssertNotEqual(restored, before)
        }
    }

    func testLiteralFrameDecodingUsesBigEndianRgb565AndTopLeftOrigin() throws {
        let current = try snapshot(time())
        var bytes = try XCTUnwrap(S8Frame.make(screen: current.side, bitmap: WaveformPanel.render(
            current, tiles: [], zoomSeconds: 8
        )))
        let pixelOffset = S8Frame.headerSize + S8Frame.commandSize
        bytes[pixelOffset] = 0xF8
        bytes[pixelOffset + 1] = 0x1F
        let decoded = try XCTUnwrap(S8Frame.decodeLiteral(bytes))
        XCTAssertEqual(decoded.width, 480)
        XCTAssertEqual(decoded.height, 272)
        XCTAssertEqual(decoded.pixel(column: 0, row: 0), Pixel(red: 255, green: 0, blue: 255))
        bytes[bytes.count - 2] = PanelSide.right.rawValue
        XCTAssertNil(S8Frame.decodeLiteral(bytes))
    }

    private func assertRigRejectsMismatches(_ cache: LiveWaveformProofCache) {
        let current = DeckSnapshot(deck: 3, elapsed: 8, duration: 16)
        let misses = [
            rigWave(current, cache: cache, session: otherSession),
            rigWave(current, cache: cache, generation: 8),
            rigWave(current, cache: cache, track: "duplicate-title"),
            rigWave(current, cache: cache, track: nil)
        ]
        let timingOnly = rigWave(current).render()
        for miss in misses {
            XCTAssertEqual(miss.render(), timingOnly)
        }
        XCTAssertNotEqual(misses[0], misses[1], "Different proof identities cannot share a render cache key")
        for deck in [
            DeckSnapshot(deck: 4, elapsed: 8, duration: 16),
            DeckSnapshot(deck: 3, elapsed: 8, duration: 18),
            DeckSnapshot(deck: 3, duration: 16),
            DeckSnapshot(deck: 3, elapsed: 8, duration: 16, notice: "Deck telemetry stale")
        ] {
            XCTAssertEqual(rigWave(deck, cache: cache).render(), rigWave(deck).render())
        }
    }

    private func rigWave(
        _ deck: DeckSnapshot, cache: LiveWaveformProofCache? = nil, session: String = testSession,
        generation: UInt64? = 7, track: String? = "a-file"
    ) -> RigWaveformPresentation {
        RigWaveformPresentation(deck: deck, sessionID: session, generation: generation, trackID: track,
                                cache: cache, zoom: 8)
    }

    private func withRigProofCache(_ use: (URL, LiveWaveformProofCache) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let manifest = directory.appendingPathComponent("proof.json")
        try tileData(origin: -4096, session: testSession, generation: 7)
            .write(to: directory.appendingPathComponent("tile.json"))
        try writeRigManifest(manifest)
        let cache = LiveWaveformProofCache(url: manifest)
        let reading = rigProofReading()
        awaitCondition("proof preloaded") { !cache.latest(for: reading).tiles.isEmpty }
        try use(manifest, cache)
    }

    private func writeRigManifest(_ url: URL) throws {
        let binding: [String: Any] = [
            "session_id": testSession, "deck": 3, "load_generation": 7,
            "track_id": "a-file", "recording_id": "a-file", "digest": digest,
            "deck_duration_seconds": 16, "origin_seconds": 0, "tiles": ["tile.json"]
        ]
        let manifest: [String: Any] = ["version": 1, "bindings": [binding]]
        try JSONSerialization.data(withJSONObject: manifest).write(to: url, options: .atomic)
    }

    private func rigProofReading() -> LiveWaveformReading {
        let snapshot = WaveformSnapshot(liveDeck: 3, state: .paused, time: 8, duration: 16, identity: .resolved)
        return LiveWaveformReading(
            snapshot: snapshot,
            resolvedKey: WaveformProofKey(deck: 3, sessionID: testSession, generation: 7, trackID: "a-file")
        )
    }

    private func panel(_ input: WaveformSnapshot, tiles: [WaveformTile]) throws -> Bitmap {
        let panel = WaveformPanel.render(input, tiles: tiles, zoomSeconds: 8)
        let bytes = try XCTUnwrap(S8Frame.make(screen: input.side, bitmap: panel))
        return try XCTUnwrap(S8Frame.decodeLiteral(bytes))
    }

    private func snapshot(_ source: [String: Any]) throws -> WaveformSnapshot {
        let input = try WaveformSnapshot.decode(JSONSerialization.data(withJSONObject: source))
        return try XCTUnwrap(input.snapshots.first)
    }

    private func time(
        elapsed: Double = 8, duration: Double? = 16, state: String = "paused", deck: Int = 3, session: String = "one",
        generation: Int = 7, identity: String = "resolved", recording: Bool = true, recordingId: String = "a-file",
        fileDigest: String? = nil, zoomSeconds: Double? = nil, trackId: String = "a-file"
    ) -> [String: Any] {
        var sample: [String: Any] = [
            "schema": "deck-state/2", "type": "deck", "deck": deck, "session_id": session,
            "load_generation": generation, "sequence": 1, "state": state, "time": elapsed,
            "duration": (duration as Any?) ?? NSNull(),
            "identity": identity, "track_id": trackId, "observation_age_ms": 0
        ]
        if recording {
            sample["recording"] = ["recording_id": recordingId, "digest": fileDigest ?? digest]
        }
        if let zoomSeconds {
            sample["zoom_seconds"] = zoomSeconds
        }
        return sample
    }

    private func tile(origin: Int = -4096, session: String = "one", generation: Int = 7) throws -> WaveformTile {
        try WaveformTile.decode(tileData(origin: origin, session: session, generation: generation))
    }

    private func tileData(origin: Int, session: String, generation: Int) throws -> Data {
        let peak = [-16384, 16384]
        let zoom: [[Int]?] = (0 ..< 480).map { column in
            let start = origin + column * 256
            return start < 16384 && start + 256 > 0 ? peak : nil
        }
        let source: [String: Any] = [
            "version": 1, "recording_id": "a-file", "session_id": session, "generation": generation,
            "status": "available", "digest": digest, "sample_rate": 1024, "frame_count": 16384,
            "overview": Array(repeating: peak, count: 480),
            "zoom": ["origin_frame": origin, "stride_frames": 256, "extrema": zoom] as [String: Any]
        ]
        return try JSONSerialization.data(withJSONObject: source)
    }
}
