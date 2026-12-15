@testable import DJRig
import Foundation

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
