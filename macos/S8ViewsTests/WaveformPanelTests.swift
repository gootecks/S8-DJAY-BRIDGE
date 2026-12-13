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
        return try WaveformTile.decode(JSONSerialization.data(withJSONObject: source))
    }
}
