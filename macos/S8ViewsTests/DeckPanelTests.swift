@testable import S8Views
import XCTest

final class DeckSnapshotTests: XCTestCase {
    func testDecodesMinimalSnapshot() throws {
        let snapshot = try DeckSnapshot.decode(Data(#"{"schema":1,"deck":2,"title":"Soma"}"#.utf8))
        XCTAssertEqual(snapshot.deck, 2)
        XCTAssertEqual(snapshot.title, "Soma")
        XCTAssertFalse(snapshot.playing)
        XCTAssertFalse(snapshot.playbackInferred)
        XCTAssertNil(snapshot.analysis)
        XCTAssertNil(snapshot.analysisSource)
        XCTAssertEqual(snapshot.cues, [])
        XCTAssertTrue(snapshot.hasTrack)
    }

    func testRejectsOtherSchema() {
        XCTAssertThrowsError(try DeckSnapshot.decode(Data(#"{"schema":2,"deck":1}"#.utf8))) {
            XCTAssertEqual($0 as? SnapshotError, .unsupportedSchema(2))
        }
    }

    func testRoundTripKeepsAnalysisAndCues() throws {
        let analysis = DeckSnapshot.Analysis(
            amplitude: [1, 2, 3], amplitudeRate: 1, bands: [[1], [2], [3]], bandRate: 0.5, beats: [0.5, 1],
            bars: [0.5], bpm: 120
        )
        let source = DeckSnapshot(
            deck: 1, title: "A", artist: "B", bpm: "120.0", key: "8A", elapsed: 1, remaining: 2, duration: 3,
            playing: true, analysis: analysis, cues: [.init(time: 1.5, name: "Drop", color: "#FF0000")],
            analysisSource: .staleLegacy
        )
        XCTAssertEqual(try DeckSnapshot.decode(source.encoded()), source)
    }

    func testLegacyPlaybackEncodingDoesNotAddAField() throws {
        let source = DeckSnapshot(deck: 2, title: "Soma", playing: true)
        XCTAssertEqual(try source.encoded(), Data("""
        {
          "cues" : [

          ],
          "deck" : 2,
          "playing" : true,
          "schema" : 1,
          "title" : "Soma"
        }
        """.utf8))
    }

    func testRoundTripKeepsEstimatedPause() throws {
        let source = DeckSnapshot(deck: 2, title: "La Noche 2", elapsed: 31.524187, playbackInferred: true)
        XCTAssertEqual(try DeckSnapshot.decode(source.encoded()), source)
    }

    func testPositionFallsBackToDurationMinusRemaining() {
        let snapshot = DeckSnapshot(deck: 1, title: "A", remaining: 40, duration: 100)
        XCTAssertEqual(snapshot.position, 60)
        XCTAssertNil(DeckSnapshot(deck: 1, title: "A", remaining: 40).position)
    }

    func testTimeFormat() {
        XCTAssertEqual(DeckTime.format(125.9), "2:05")
        XCTAssertEqual(DeckTime.format(5, negative: true), "-0:05")
        XCTAssertEqual(DeckTime.format(nil), "\u{2013}")
    }
}

final class DeckPanelTests: XCTestCase {
    private let background = Pixel(red: 8, green: 10, blue: 14)
    private let surface = Pixel(red: 26, green: 31, blue: 40)
    private let playhead = Pixel(red: 240, green: 243, blue: 248)

    private func differing(_ bitmap: Bitmap, rows: Range<Int>, from color: Pixel) -> Int {
        rows.reduce(0) { total, row in
            total + (0 ..< bitmap.width).filter { bitmap.pixel(column: $0, row: row) != color }.count
        }
    }

    private func analyzed(elapsed: Double? = 50, source: DeckSnapshot.AnalysisSource? = nil) -> DeckSnapshot {
        let analysis = DeckSnapshot.Analysis(
            amplitude: Array(repeating: 100, count: 100), amplitudeRate: 1,
            bands: [100, 0, 0].map { Array(repeating: $0 == 100 ? 255 : 0, count: 100) },
            bandRate: 1, beats: stride(from: 0.0, to: 100, by: 2).map { $0 },
            bars: stride(from: 0.0, to: 100, by: 4).map { $0 }
        )
        return DeckSnapshot(
            deck: 1, title: "Soma", artist: "Skrillex", bpm: "140.0", key: "8A", elapsed: elapsed, duration: 100,
            playing: true, analysis: analysis, cues: [.init(time: 25, name: "A", color: "#00FF00")],
            analysisSource: source
        )
    }

    func testRendersFullPanel() {
        let bitmap = DeckPanelRenderer.render(analyzed())
        XCTAssertEqual(bitmap.width, Metrics.width)
        XCTAssertEqual(bitmap.height, Metrics.height)
    }

    func testEstimatedPlaybackUpdatesOnlyTheStatus() {
        for playing in [false, true] {
            let observed = DeckSnapshot(
                deck: 2, title: "La Noche 2", elapsed: 31.524187, duration: 180, playing: playing
            )
            let inferred = DeckSnapshot(
                deck: 2, title: "La Noche 2", elapsed: 31.524187, duration: 180,
                playing: playing, playbackInferred: true
            )
            let observedBitmap = DeckPanelRenderer.render(observed)
            let inferredBitmap = DeckPanelRenderer.render(inferred)
            let status = playing ? "PLAYING" : "PAUSED"
            let color = playing ? Palette.key : Palette.dim
            assertStatus(status, color: color, in: observedBitmap)
            assertStatus("\(status) (EST.)", color: color, in: inferredBitmap)
            let bodyOffset = 32 * Metrics.width * 4
            XCTAssertTrue(observedBitmap.rgba[bodyOffset...].elementsEqual(inferredBitmap.rgba[bodyOffset...]))
        }
    }

    private func assertStatus(_ text: String, color: RGB, in bitmap: Bitmap) {
        let canvas = Canvas()
        let style = TextStyle(size: 12, bold: true, color: color, align: .right)
        let left = 328
        let right: CGFloat = 468
        XCTAssertLessThanOrEqual(canvas.measure(text, style), right - CGFloat(left))

        canvas.fill(CGRect(x: 0, y: 0, width: Metrics.width, height: Metrics.height), Palette.background)
        canvas.text(text, at: CGPoint(x: right, y: 22), style)
        let expected = canvas.bitmap
        let statusMatches = (0 ..< 32).allSatisfy { row in
            let range = (row * Metrics.width + left) * 4 ..< ((row + 1) * Metrics.width) * 4
            return bitmap.rgba[range].elementsEqual(expected.rgba[range])
        }
        XCTAssertTrue(statusMatches, "Expected \(text) to fit in the status area")
    }

    func testNoTrackIsExplicitEmptyState() {
        let bitmap = DeckPanelRenderer.render(DeckSnapshot(deck: 3))
        XCTAssertGreaterThan(differing(bitmap, rows: 130 ..< 160, from: background), 100)
        XCTAssertEqual(differing(bitmap, rows: 170 ..< 266, from: background), 0)
        XCTAssertNotEqual(bitmap, DeckPanelRenderer.render(DeckSnapshot(deck: 3, notice: "djay is not running")))
        XCTAssertEqual(bitmap, DeckPanelRenderer.render(DeckSnapshot(deck: 3, playbackInferred: true)))
    }

    func testTrackWithoutAnalysisShowsNoAnalysisBox() {
        let bitmap = DeckPanelRenderer.render(DeckSnapshot(deck: 1, title: "Soma", artist: "Skrillex"))
        XCTAssertEqual(bitmap.pixel(column: 100, row: 140), surface)
        XCTAssertGreaterThan(differing(bitmap, rows: 190 ..< 210, from: surface), 100)
    }

    func testUnsupportedV6IsNotTheMissingAnalysisPage() {
        let missing = DeckPanelRenderer.render(.init(deck: 1, title: "Soma", analysisSource: .missing))
        let unsupported = DeckPanelRenderer.render(.init(deck: 1, title: "Soma", analysisSource: .unsupportedV6))
        XCTAssertNotEqual(unsupported, missing)
        XCTAssertEqual(unsupported.pixel(column: 100, row: 140), surface)
        XCTAssertGreaterThan(differing(unsupported, rows: 185 ..< 205, from: surface), 100)
    }

    func testLegacyWarningDistinguishesStaleFallbackWithoutChangingTheWaveform() {
        let current = DeckPanelRenderer.render(analyzed(source: .current))
        let legacy = DeckPanelRenderer.render(analyzed(source: .legacy))
        let stale = DeckPanelRenderer.render(analyzed(source: .staleLegacy))
        let rows = 59 ..< 74
        let legacyMarks = differing(legacy, rows: rows, from: background)
        XCTAssertGreaterThan(legacyMarks, differing(current, rows: rows, from: background))
        XCTAssertGreaterThan(differing(stale, rows: rows, from: background), legacyMarks)
        XCTAssertTrue((12 ..< 468).allSatisfy { column in
            stale.pixel(column: column, row: 194) == current.pixel(column: column, row: 194)
        })
    }

    func testPlayheadAndWaveformPlacement() {
        let bitmap = DeckPanelRenderer.render(analyzed(elapsed: 50))
        XCTAssertEqual(bitmap.pixel(column: 240, row: 138), playhead)
        XCTAssertEqual(bitmap.pixel(column: 100, row: 138), surface)
        XCTAssertNotEqual(bitmap.pixel(column: 100, row: 194), surface)
        XCTAssertNotEqual(bitmap.pixel(column: 400, row: 194), surface)
    }

    func testPlayedPartIsDimmerThanUnplayed() {
        let bitmap = DeckPanelRenderer.render(analyzed(elapsed: 50))
        let played = bitmap.pixel(column: 100, row: 194)
        let unplayed = bitmap.pixel(column: 400, row: 194)
        XCTAssertLessThan(Int(played.blue), Int(unplayed.blue))
    }

    func testPlayheadMovesWithElapsed() {
        let early = DeckPanelRenderer.render(analyzed(elapsed: 10))
        XCTAssertEqual(early.pixel(column: 12 + 45, row: 138), playhead)
        XCTAssertEqual(early.pixel(column: 240, row: 138), surface)
    }

    func testCueMarkerUsesCueColor() {
        let bitmap = DeckPanelRenderer.render(analyzed())
        XCTAssertEqual(bitmap.pixel(column: 12 + 114, row: 133), Pixel(red: 0, green: 255, blue: 0))
    }

    func testBeatTicksOnlyWhenSpacingAllowsIt() {
        let dense = analyzed()
        let sparse = DeckSnapshot(
            deck: 1, title: "Soma", elapsed: 50, duration: 1000,
            analysis: .init(
                amplitude: Array(repeating: 100, count: 1000), amplitudeRate: 1,
                beats: stride(from: 0.0, to: 1000, by: 1).map { $0 }, bars: [0]
            )
        )
        let denseRows = differing(DeckPanelRenderer.render(dense), rows: 257 ..< 260, from: surface)
        let bare = DeckSnapshot(
            deck: 1, title: "Soma", elapsed: 50, duration: 1000,
            analysis: .init(amplitude: Array(repeating: 100, count: 1000), amplitudeRate: 1, bars: [0])
        )
        let sparseRows = differing(DeckPanelRenderer.render(sparse), rows: 257 ..< 260, from: surface)
        let bareRows = differing(DeckPanelRenderer.render(bare), rows: 257 ..< 260, from: surface)
        XCTAssertGreaterThan(denseRows, 100)
        XCTAssertEqual(sparseRows, bareRows)
    }
}
