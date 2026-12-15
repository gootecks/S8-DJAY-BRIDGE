@testable import DJRig
import Foundation
import S8Views

struct WaveformCaptureReplay {
    private var feed = RigFeedState(phase: .open)
    private let decoder = HubFrame.makeDecoder()

    mutating func reset(_ state: RigFeedState) {
        feed = state
    }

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

    @MainActor
    func capture(at now: Double, in workspace: RigWorkspace) throws -> [PanelSide: CapturedRecord] {
        try captureWorkspace(workspace, decks: read(at: now, in: workspace).decks)
    }
}

struct WaveformTransportSample {
    let transition: String
    let elapsed: Double
    let playing: Bool

    static let sequence = [
        Self(transition: "seek", elapsed: 12, playing: true),
        Self(transition: "loop", elapsed: 11, playing: true),
        Self(transition: "wrap", elapsed: 9, playing: true),
        Self(transition: "playback", elapsed: 9, playing: false),
        Self(transition: "playback", elapsed: 16, playing: false)
    ]

    static let moving = Self(transition: "motion", elapsed: 5, playing: true)
    static let parked = Self(transition: "playback", elapsed: 13, playing: false)

    var fields: [String: Any] {
        var fields: [String: Any] = [
            "time": elapsed, "state": playing ? "playing" : "paused",
            "playing": playing, "transition": transition
        ]
        if transition == "loop" || transition == "wrap" {
            fields["loop_active"] = true
            fields["loop_in"] = 9
            fields["loop_out"] = 12
        }
        return fields
    }
}

/// Distinct recordings with known sample positions, including a stride change at each seam.
enum WaveformSeamFixture {
    private struct Tile {
        let index: Int
        let amplitude: Int
        var suffix: String = ""
    }

    static func track(_ deck: Int) -> String {
        "verified-seam-deck-\(deck)"
    }

    static func writeManifest(_ url: URL, conflictingTile: Bool = false) throws {
        let directory = url.deletingLastPathComponent()
        var bindings: [[String: Any]] = []
        for deck in 3 ... 4 {
            let digest = String(repeating: deck == 3 ? "cd" : "ef", count: 32)
            let amplitudes = deck == 3 ? [6000, 22000, 12000] : [12000, 26000, 6500]
            let overview = (0 ..< 480).map { column in
                let amplitude = amplitudes[column < 120 ? 0 : (column < 360 ? 1 : 2)]
                return [-amplitude, amplitude]
            }
            var names: [String] = []
            for (index, amplitude) in amplitudes.enumerated() {
                let tile = Tile(index: index, amplitude: amplitude)
                try names.append(writeTile(tile, in: directory, deck: deck, digest: digest, overview: overview))
            }
            if conflictingTile, deck == 3 {
                // Same aligned origin/stride, contradictory extrema for the same PCM frames.
                let tile = Tile(index: 0, amplitude: 6500, suffix: "-conflict")
                try names.append(writeTile(tile, in: directory, deck: deck, digest: digest, overview: overview))
            }
            bindings.append([
                "session_id": rigSession, "deck": deck, "load_generation": 1,
                "track_id": track(deck), "recording_id": track(deck), "digest": digest,
                "deck_duration_seconds": 16, "origin_seconds": 0, "tiles": Array(names.reversed())
            ])
        }
        try write(["version": 1, "bindings": bindings], to: url)
    }

    private static func writeTile(
        _ tile: Tile, in directory: URL, deck: Int, digest: String, overview: [[Int]]
    ) throws -> String {
        let name = "deck-\(deck)-tile-\(tile.index)\(tile.suffix).json"
        let location = directory.appendingPathComponent(name)
        if !FileManager.default.fileExists(atPath: location.path) {
            let payload: [String: Any] = [
                "version": 1, "session_id": rigSession, "generation": 1, "recording_id": track(deck),
                "digest": digest, "status": "available", "sample_rate": 30720, "frame_count": 491_520,
                "overview": overview,
                "zoom": [
                    "origin_frame": [0, 122_880, 368_640][tile.index], "stride_frames": tile.index == 1 ? 512 : 256,
                    "extrema": Array(repeating: [-tile.amplitude, tile.amplitude], count: 480)
                ]
            ]
            try write(payload, to: location)
        }
        return name
    }

    private static func write(_ object: [String: Any], to url: URL) throws {
        try JSONSerialization.data(withJSONObject: object).write(to: url, options: .atomic)
    }
}
