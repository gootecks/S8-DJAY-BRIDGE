@testable import S8Views
import XCTest

final class RigCueRenderingTests: XCTestCase {
    private typealias Cue = DeckSnapshot.Cue

    private let cues = [
        Cue(time: 4, name: "Intro", color: "#e24ac5"), Cue(time: 6, name: "No saved colour"),
        Cue(time: 8, name: "Drop", color: "398Dd7"), Cue(time: 10, color: "+F1234"),
        Cue(time: 12, color: "amber"), Cue(time: 14, color: "#000000")
    ]
    private let invalidTimes = [-Double.infinity, -0.01, .nan, 16.01, .infinity].map {
        Cue(time: $0, color: "#e24ac5")
    }

    private let neutral = Pixel(red: 150, green: 160, blue: 176)
    private let hollow = Pixel(red: 8, green: 10, blue: 14)
    private let light = Pixel(red: 240, green: 243, blue: 248)
    private let purple = Pixel(red: 226, green: 74, blue: 197)
    private let blue = Pixel(red: 57, green: 141, blue: 215)
    private let black = Pixel(red: 0, green: 0, blue: 0)
    private let waveform = Pixel(red: 47, green: 210, blue: 198)

    func testStandardProgressDrawsSavedCueFlagsOnlyWithKnownTiming() throws {
        let frame = standard(deck(cues: cues))
        assertCueFlags(frame, at: 88)
        XCTAssertEqual(frame.pixel(column: 240, row: 98), light)
        XCTAssertEqual(standard(deck(cues: invalidTimes)), standard(deck()))
        XCTAssertEqual(standard(deck(cues: cues, position: nil)), standard(deck(position: nil)))
        XCTAssertEqual(standard(deck(cues: cues, duration: nil)), standard(deck(duration: nil)))
        try export(frame, named: "standard")
    }

    func testTimeOnlyWaveformDrawsSavedCueFlagsWithoutWaveformProof() throws {
        let frame = timeOnly(deck(cues: cues))
        assertCueFlags(frame, at: 212)
        XCTAssertEqual(frame.pixel(column: 240, row: 225), light)
        XCTAssertEqual(timeOnly(deck(cues: invalidTimes)), timeOnly(deck()))
        XCTAssertEqual(timeOnly(deck(cues: cues, position: nil)), timeOnly(deck(position: nil)))
        XCTAssertEqual(timeOnly(deck(cues: cues, duration: nil)), timeOnly(deck(duration: nil)))
        try export(frame, named: "time-only")
    }

    func testVerifiedWaveformDrawsOverviewAndOnlyVisibleDetailCues() throws {
        let tile = try tile()
        let key = WaveformProofKey(deck: 1, sessionID: String(repeating: "0", count: 32), generation: 1, trackID: "a")
        let snapshot = WaveformSnapshot(liveDeck: 1, state: .paused, time: 8, duration: 16, identity: .resolved)
        let reading = LiveWaveformReading(snapshot: snapshot, resolvedKey: key)
        func render(_ cues: [Cue]) -> Bitmap {
            WaveformPanel.render(reading, verified: [tile], zoomSeconds: 8, playbackInferred: false, cues: cues)
        }
        let frame = render(cues)
        assertCueFlags(frame, at: 212)
        XCTAssertEqual(frame.pixel(column: 240, row: 89), light)
        XCTAssertEqual(frame.pixel(column: 243, row: 89), blue)
        XCTAssertEqual(frame.pixel(column: 126, row: 87), neutral)
        XCTAssertEqual(frame.pixel(column: 126, row: 89), hollow)
        XCTAssertEqual(frame.pixel(column: 354, row: 87), neutral)
        XCTAssertEqual(frame.pixel(column: 354, row: 89), hollow)
        XCTAssertEqual(frame.pixel(column: 420, row: 129), waveform)
        XCTAssertEqual(render(invalidTimes), render([]))
        // The cue at 14 s must stay in the overview, not clamp onto the 12 s viewport edge.
        XCTAssertEqual(frame.pixel(column: 464, row: 89), hollow)
        try export(frame, named: "verified")
    }

    private func assertCueFlags(
        _ frame: Bitmap, at top: Int, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(frame.pixel(column: 126, row: top + 3), purple, file: file, line: line)
        XCTAssertEqual(frame.pixel(column: 243, row: top + 3), blue, file: file, line: line)
        for column in [183, 297, 354] {
            XCTAssertEqual(frame.pixel(column: column, row: top + 1), neutral, file: file, line: line)
            XCTAssertEqual(frame.pixel(column: column, row: top + 3), hollow, file: file, line: line)
        }
        XCTAssertEqual(frame.pixel(column: 411, row: top + 1), light, file: file, line: line)
        XCTAssertEqual(frame.pixel(column: 411, row: top + 3), black, file: file, line: line)
    }

    private func deck(cues: [Cue] = [], position: Double? = 8, duration: Double? = 16) -> DeckSnapshot {
        DeckSnapshot(deck: 1, title: "Track", elapsed: position, duration: duration, cues: cues)
    }

    private func standard(_ deck: DeckSnapshot) -> Bitmap {
        RigPageRenderer.render(RigPageInput(page: .deck, deck: deck))
    }

    private func timeOnly(_ deck: DeckSnapshot) -> Bitmap {
        RigWaveformPresentation(deck: deck, sessionID: nil, generation: nil, trackID: nil, cache: nil, zoom: 8).render()
    }

    private func tile() throws -> WaveformTile {
        let peak = [-16384, 16384]
        let zoom: [[Int]?] = (0 ..< Metrics.width).map { $0 < 64 ? peak : nil }
        let data: [String: Any] = [
            "version": 1, "status": "available", "recording_id": "a", "session_id": String(repeating: "0", count: 32),
            "generation": 1, "digest": String(repeating: "a", count: 64), "frame_count": 16384, "sample_rate": 1024,
            "overview": Array(repeating: peak, count: Metrics.width),
            "zoom": ["origin_frame": 0, "stride_frames": 256, "extrema": zoom] as [String: Any]
        ]
        return try WaveformTile.decode(JSONSerialization.data(withJSONObject: data))
    }

    private func export(_ bitmap: Bitmap, named name: String) throws {
        guard let path = ProcessInfo.processInfo.environment["RIG_PAGE_PNG_DIR"] else { return }
        let directory = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let frame = try XCTUnwrap(S8Frame.make(screen: .left, bitmap: bitmap))
        let decoded = try XCTUnwrap(S8Frame.decodeLiteral(frame))
        XCTAssertTrue(decoded.writePNG(to: directory.appendingPathComponent("rig-cues-\(name).png")))
    }
}
