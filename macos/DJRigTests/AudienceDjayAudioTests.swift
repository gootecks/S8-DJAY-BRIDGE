@testable import DJRig
import Foundation
import XCTest

final class AudienceDjayAudioTests: XCTestCase {
    func testLatestSavedStereoSetupUsesUIDsAndOneBasedChannels() throws {
        let routes = try decode([
            config(main: ["device": "built-in"], cue: ["device": "interface", "channelOffset": 2]),
            config(main: ["device": "interface"], cue: ["device": "built-in"])
        ])
        XCTAssertEqual(routes, AudienceDjayAudio(main: "Built-in Speakers", cue: "External Interface ch 3–4"))
    }

    func testUnavailableLatestMainIsNotReplacedWithOlderOrDefaultOutput() throws {
        let routes = try decode([
            config(main: ["device": "disconnected"], cue: ["device": "interface"]),
            config(main: ["device": "built-in"])
        ])
        XCTAssertEqual(routes, AudienceDjayAudio(main: nil, cue: "External Interface ch 1–2"))
    }

    func testInvalidCueDoesNotHideVerifiedMain() throws {
        let invalidOffsets: [Any] = [-1, 3, Int.max, true, "2", 1.5]
        for offset in invalidOffsets {
            let routes = try decode([
                config(main: ["device": "built-in"], cue: ["device": "interface", "channelOffset": offset])
            ])
            XCTAssertEqual(routes, AudienceDjayAudio(main: "Built-in Speakers", cue: nil), "Offset: \(offset)")
        }
    }

    func testMissingOrMalformedLatestDoesNotFallBackToHistory() throws {
        let unknown = AudienceDjayAudio(main: nil, cue: nil)
        XCTAssertEqual(try decode([]), unknown)
        XCTAssertEqual(try decode(["not a configuration", config(main: ["device": "built-in"])]), unknown)
        XCTAssertEqual(try decode([config(main: ["device": "mono"])]), unknown)
        let malformed = AudienceDjayAudio.decodeSaved(Data("not a plist".utf8)) { _ in ("Unrelated Device", 2) }
        XCTAssertEqual(malformed, unknown)
    }

    func testUnsupportedLatestMixerAndChannelModesDoNotProduceLabels() throws {
        let unsupported: [[String: Any]] = [
            ["mixerMode": 1], ["mixerMode": false], ["channelConfiguration": 1], ["splitOutput": true]
        ]
        let stereo = config(main: ["device": "built-in"])
        for options in unsupported {
            let latest = stereo.merging(options) { _, replacement in replacement }
            XCTAssertEqual(try decode([latest, stereo]), AudienceDjayAudio(main: nil, cue: nil), "\(options)")
        }
    }

    private func config(main: [String: Any], cue: [String: Any] = [:]) -> [String: Any] {
        ["mixerMode": 0, "channelConfiguration": 0, "masterDevicePort": main, "monitorDevicePort": cue]
    }

    private func decode(_ configs: [Any]) throws -> AudienceDjayAudio {
        let data = try PropertyListSerialization.data(
            fromPropertyList: ["DJAudioConfigurations": configs], format: .binary, options: 0
        )
        let devices = [
            "built-in": ("Built-in Speakers", 2),
            "interface": ("External Interface", 4),
            "mono": ("Mono", 1)
        ]
        return AudienceDjayAudio.decodeSaved(data) { devices[$0] }
    }
}
