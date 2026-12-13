@testable import S8Views
import XCTest

final class LiveWaveformProofTests: XCTestCase {
    private let digest = String(repeating: "d", count: 64)
    private let waveform = Pixel(red: 47, green: 210, blue: 198)

    func testVerifiedNeighborsScrollAcrossTwoSeamsButNotGaps() throws {
        try withProofFiles { proof in
            try exportTiles(beside: proof)
            try writeBinding(proof, changing: ["tiles": ["tile-3.json", "tile-1.json", "tile-2.json"]])
            let verified = try LiveWaveformProofs(url: proof)
            let nearSeam = try reading(at: 10)
            let tiles = verified.tiles(for: nearSeam)
            XCTAssertEqual(tiles.count, 3)
            let frame = WaveformPanel.render(nearSeam, verified: tiles, zoomSeconds: 8)
            XCTAssertEqual(frame.pixel(column: 42, row: 130), waveform, "Before the first seam")
            XCTAssertEqual(frame.pixel(column: 209, row: 130), waveform, "Between seams")
            XCTAssertEqual(frame.pixel(column: 415, row: 130), waveform, "After the next seam")
            let shifted = try reading(at: 8.5)
            let scrolled = WaveformPanel.render(shifted, verified: verified.tiles(for: shifted), zoomSeconds: 8)
            // A stronger peak in the final tile enters from the right as its origin moves left.
            XCTAssertEqual(frame.pixel(column: 395, row: 107), waveform)
            XCTAssertNotEqual(scrolled.pixel(column: 395, row: 107), waveform)

            try writeBinding(proof, changing: ["tiles": ["tile-1.json", "tile-3.json"]])
            let gapTiles = try LiveWaveformProofs(url: proof).tiles(for: nearSeam)
            let gap = WaveformPanel.render(nearSeam, verified: gapTiles, zoomSeconds: 8)
            XCTAssertNotEqual(gap.pixel(column: 42, row: 130), waveform)
            XCTAssertEqual(gap.pixel(column: 100, row: 226), waveform, "The overview survived")
        }
    }

    func testProofMustBeIndependentAndSpecificToAnAlignedCurrentLoad() throws {
        try withProofFiles { proof in
            try exportTiles(beside: proof)
            let loaded = try reading(at: 8)
            XCTAssertThrowsError(try LiveWaveformProofs(url: proof))
            for invalid: [String: Any] in [
                ["digest": String(repeating: "e", count: 64)], ["origin_seconds": 0.01],
                ["deck_duration_seconds": 16.06], ["track_id": "another-track"], ["recording_id": "another-track"],
                ["session_id": otherSession], ["load_generation": 8], ["tiles": ["../tile-1.json"]]
            ] {
                try writeBinding(proof, changing: invalid)
                XCTAssertThrowsError(try LiveWaveformProofs(url: proof), "\(invalid)")
            }
            try writeBinding(proof)
            let proofs = try LiveWaveformProofs(url: proof)
            XCTAssertFalse(proofs.tiles(for: loaded).isEmpty)
            XCTAssertTrue(try proofs.tiles(for: reading(at: 8, deckNumber: 4)).isEmpty)
            XCTAssertTrue(try proofs.tiles(for: reading(at: 8, generation: 8)).isEmpty)
            XCTAssertTrue(try proofs.tiles(for: reading(at: 8, track: nil)).isEmpty)
            XCTAssertTrue(try proofs.tiles(for: reading(at: 8, duration: 18)).isEmpty)
            XCTAssertTrue(try proofs.tiles(for: reading(at: 8, session: otherSession)).isEmpty)
        }
    }

    func testManifestAtomicReplacementRevokesPreviousProofAndPreloadsReplacement() throws {
        try withProofFiles { proof in
            try exportTiles(beside: proof)
            let reading = try reading(at: 8)
            let cache = LiveWaveformProofCache(url: proof)
            XCTAssertTrue(cache.latest(for: reading).tiles.isEmpty)
            try writeBinding(proof, changing: ["tiles": ["tile-1.json"]])
            awaitCondition("first manifest is preloaded") { cache.latest(for: reading).tiles.count == 1 }
            try writeBinding(proof, changing: ["origin_seconds": 1])
            awaitCondition("invalid replacement revokes previous proof") { cache.latest(for: reading).tiles.isEmpty }
            try writeBinding(proof, changing: ["tiles": ["tile-1.json", "tile-2.json"]])
            awaitCondition("replacement preloads different tiles") { cache.latest(for: reading).tiles.count == 2 }
        }
    }

    private func withProofFiles(_ use: (URL) throws -> Void) throws {
        let package = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let directory = package.appendingPathComponent(".build/live-waveform-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try use(directory.appendingPathComponent("proof.json"))
    }

    private func writeBinding(_ url: URL, changing: [String: Any] = [:]) throws {
        let binding: [String: Any] = [
            "session_id": testSession, "deck": 3, "load_generation": 7,
            "track_id": "synthetic-track", "recording_id": "synthetic-track", "digest": digest,
            "deck_duration_seconds": 16, "origin_seconds": 0, "tiles": ["tile-1.json"]
        ]
        let root: [String: Any] = ["version": 1, "bindings": [binding.merging(changing) { _, new in new }]]
        try JSONSerialization.data(withJSONObject: root).write(to: url, options: .atomic)
    }

    private func exportTiles(beside proof: URL) throws {
        let parent = proof.deletingLastPathComponent()
        for tile in 1 ... 3 {
            let peak = tile == 3 ? [-24000, 24000] : [-14000, 14000]
            let pack: [String: Any] = [
                "version": 1, "status": "available", "session_id": testSession, "generation": 7,
                "recording_id": "synthetic-track", "digest": digest, "sample_rate": 30720, "frame_count": 491_520,
                "overview": Array(repeating: [-14000, 14000], count: 480),
                "zoom": ["origin_frame": tile * 122_880, "stride_frames": 256,
                         "extrema": Array(repeating: peak, count: 480)] as [String: Any]
            ]
            let path = parent.appendingPathComponent("tile-\(tile).json")
            try JSONSerialization.data(withJSONObject: pack).write(to: path)
        }
    }

    private func reading(
        at time: Double, deckNumber: Int = 3, generation: UInt64 = 7, track: String? = "synthetic-track",
        duration: Double = 16, session: String = testSession
    ) throws -> LiveWaveformReading {
        var state = LiveWaveformState()
        try deliver(source(1, at: 1000, session: session), to: &state)
        var object = deck(
            2, at: 1010, number: deckNumber, time: time, track: track, generation: generation, session: session
        )
        object["duration"] = duration
        try deliver(object, to: &state)
        return state.latest(deck: deckNumber, now: 1010)
    }
}

func awaitCondition(_ description: String, _ condition: @escaping @Sendable () -> Bool) {
    let check = XCTestExpectation(description: description)
    let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "test.waveform.observation"))
    timer.schedule(deadline: .now(), repeating: .milliseconds(10))
    timer.setEventHandler {
        guard condition() else { return }
        timer.cancel()
        check.fulfill()
    }
    timer.resume()
    defer { timer.cancel() }
    XCTAssertEqual(XCTWaiter.wait(for: [check], timeout: 3), .completed, description)
}
