@testable import DJRig
import XCTest

@MainActor
final class AudienceLayerTests: XCTestCase {
    private static let cue = Date(timeIntervalSince1970: 1_798_761_600)
    private let track = PublicTrack(title: "Approved title", artist: "Approved artist", deck: 1)
    private let recorder = AudienceRecorder()
    private var now = AudienceLayerTests.cue.addingTimeInterval(-10)
    private var uptime: TimeInterval = 100

    private func beginPreview() -> AudienceManager {
        let manager = AudienceManager(
            now: { [unowned self] in now }, presenter: recorder.presenter, uptime: { [unowned self] in uptime }
        )
        manager.timeZoneText = "UTC"
        manager.applySchedule()
        manager.armPreview()
        return manager
    }

    func testAllEightCombinationsThroughSingleFlagChanges() {
        let manager = beginPreview()
        defer { manager.shutdown() }
        manager.update(.text(track))
        manager.setShareTrack(true)

        // Each transition changes only one flag; none may reset an unrelated layer.
        let steps: [(AudienceLayers, PublicScene)] = [
            (.visual, .visual),
            ([.visual, .nowPlaying], composed(visual: true, track: track)),
            (.nowPlaying, .nowPlaying(track)),
            ([.nowPlaying, .countdown], composed(track: track, seconds: 10)),
            ([.visual, .nowPlaying, .countdown], composed(visual: true, track: track, seconds: 10)),
            ([.visual, .countdown], composed(visual: true, seconds: 10)),
            (.countdown, .countdown(10)),
            ([], .blackout)
        ]
        var previous: AudienceLayers = []
        for (expected, scene) in steps {
            let changed = previous.symmetricDifference(expected)
            manager.setLayer(changed, enabled: expected.contains(changed))
            XCTAssertEqual(manager.layers, expected)
            XCTAssertEqual(manager.visibleLayers, expected)
            XCTAssertEqual(recorder.scenes.last, scene)
            previous = expected
        }
        XCTAssertTrue(manager.armed, "All off is not Stop")
        XCTAssertFalse(manager.cutActive, "All off is not the manual override")
        XCTAssertEqual(recorder.closes, 0)
        manager.setLayer(.visual, enabled: true)
        XCTAssertEqual(recorder.scenes.last, .visual, "No Resume is needed when a layer is turned on")
    }

    func testBlackoutRetainsEditsAndDoesNotRestoreRevokedConsent() {
        let manager = beginPreview()
        defer { manager.shutdown() }
        manager.setShareTrack(true)
        manager.update(.text(track))
        manager.setLayer(.nowPlaying, enabled: true)
        XCTAssertEqual(manager.visibleLayers, .nowPlaying)

        manager.cutToBlack()
        XCTAssertEqual(recorder.scenes.last, .blackout, "Blackout must present before returning")
        let blackedOut = recorder.scenes.count
        manager.locked = true
        manager.setShareTrack(false)
        manager.setShareTrack(true)
        manager.setLayer(.visual, enabled: true)
        manager.setLayer(.countdown, enabled: true)
        manager.setLayer(.visual, enabled: false)
        manager.setLayer(.visual, enabled: true)
        now.addTimeInterval(3)
        manager.tick()
        XCTAssertTrue(manager.cutActive)
        XCTAssertEqual(manager.layers, [.visual, .countdown, .nowPlaying])
        XCTAssertTrue(manager.visibleLayers.isEmpty)
        XCTAssertEqual(recorder.scenes.last, .blackout)
        XCTAssertTrue(recorder.scenes.dropFirst(blackedOut).allSatisfy { $0 == .blackout })

        manager.resume()
        XCTAssertFalse(manager.shareTrack)
        XCTAssertEqual(manager.visibleLayers, [.visual, .countdown])
        XCTAssertEqual(recorder.scenes.last, composed(visual: true, seconds: 7))
        manager.disarm()
        XCTAssertFalse(manager.armed, "Stop remains available under lock")
    }

    func testRapidEditsAtTheCueAndEndKeepOneCelebrationAboveTheDecks() {
        let manager = beginPreview()
        defer { manager.shutdown() }
        manager.setShareTrack(true)
        manager.update(.text(track))
        manager.setLayer(.visual, enabled: true)
        manager.setLayer(.nowPlaying, enabled: true)
        manager.setLayer(.countdown, enabled: true)
        now = Self.cue.addingTimeInterval(-0.1)
        manager.setLayer(.nowPlaying, enabled: false)
        manager.setLayer(.nowPlaying, enabled: true)
        XCTAssertEqual(manager.scene, composed(visual: true, track: track, seconds: 1))

        now = Self.cue
        manager.tick()
        XCTAssertEqual(manager.scene, composed(visual: true, celebrating: true))
        XCTAssertEqual(manager.visibleLayers, [.visual, .countdown])
        now = Self.cue.addingTimeInterval(29.9)
        manager.setLayer(.visual, enabled: false)
        XCTAssertEqual(manager.scene, .celebration)
        manager.setLayer(.nowPlaying, enabled: false)
        manager.setLayer(.nowPlaying, enabled: true)
        manager.setLayer(.visual, enabled: true)
        XCTAssertEqual(manager.scene, composed(visual: true, celebrating: true))

        now = Self.cue.addingTimeInterval(30)
        manager.tick()
        XCTAssertEqual(manager.visibleLayers, [.visual, .nowPlaying])
        XCTAssertEqual(manager.scene, composed(visual: true, track: track))
        now = Self.cue.addingTimeInterval(1)
        manager.setLayer(.countdown, enabled: false)
        manager.setLayer(.countdown, enabled: true)
        XCTAssertEqual(manager.scene, composed(visual: true, track: track), "A finished celebration cannot replay")
    }

    func testDisablingCelebrationAndReenablingCountdownCannotReplayTheCue() {
        let manager = beginPreview()
        defer { manager.shutdown() }
        manager.setLayer(.visual, enabled: true)
        manager.setLayer(.countdown, enabled: true)
        now = Self.cue
        manager.tick()
        XCTAssertEqual(manager.scene, composed(visual: true, celebrating: true))

        manager.setLayer(.countdown, enabled: false)
        XCTAssertEqual(manager.scene, .visual)
        manager.setLayer(.countdown, enabled: true)
        XCTAssertEqual(manager.layers, [.visual, .countdown])
        XCTAssertEqual(manager.visibleLayers, .visual)
        XCTAssertEqual(manager.scene, .visual, "An interrupted celebration cannot replay")
    }

    func testRehearsalKeepsItsTargetThroughEditsAndClearsLayersAtEnd() throws {
        let manager = beginPreview()
        defer { manager.shutdown() }
        manager.setShareTrack(true)
        manager.update(.text(track))
        manager.setLayer(.visual, enabled: true)
        manager.toggleRehearsal()
        let target = try XCTUnwrap(manager.rehearsalTarget)
        XCTAssertEqual(manager.scene, composed(visual: true, seconds: 2100))
        manager.locked = true
        now = target.addingTimeInterval(-4)
        manager.setLayer(.nowPlaying, enabled: true)
        manager.setLayer(.visual, enabled: false)
        manager.setLayer(.countdown, enabled: false)
        XCTAssertEqual(manager.scene, .nowPlaying(track))
        manager.setLayer(.countdown, enabled: true)
        XCTAssertEqual(manager.rehearsalTarget, target)
        XCTAssertEqual(manager.scene, composed(track: track, seconds: 4))
        now = target
        manager.tick()
        XCTAssertEqual(manager.scene, .celebration)
        manager.setLayer(.visual, enabled: true)
        XCTAssertEqual(manager.scene, composed(visual: true, celebrating: true))
        manager.cutToBlack()
        now = target.addingTimeInterval(30)
        manager.tick()
        XCTAssertNil(manager.rehearsalTarget)
        XCTAssertTrue(manager.layers.isEmpty)
        XCTAssertTrue(manager.cutActive, "Rehearsal ending must not release Blackout")
        XCTAssertEqual(manager.scene, .blackout)
        manager.resume()
        XCTAssertTrue(manager.armed)
        XCTAssertEqual(manager.scene, .blackout, "Rehearsal ending always leaves black")
    }

    func testNowPlayingDoesNotGrantPermissionAndRearmRequiresFreshDeckProof() {
        let manager = beginPreview()
        defer { manager.shutdown() }
        manager.setLayer(.visual, enabled: true)
        manager.setLayer(.nowPlaying, enabled: true)
        manager.update(selection(expiringAt: 101))
        XCTAssertFalse(manager.shareTrack)
        XCTAssertEqual(manager.visibleLayers, .visual)
        XCTAssertNil(manager.scene.publicTrack)
        manager.setShareTrack(true)
        XCTAssertEqual(manager.scene.publicTrack, track)

        uptime = 101
        manager.tick()
        XCTAssertEqual(manager.layers, [.visual, .nowPlaying])
        XCTAssertEqual(manager.visibleLayers, .visual)
        XCTAssertNil(manager.scene.publicTrack)
        manager.update(selection(expiringAt: 103))
        XCTAssertEqual(manager.scene.publicTrack, track)

        manager.disarm()
        manager.armPreview()
        XCTAssertEqual(recorder.scenes.last, .blackout)
        XCTAssertTrue(manager.layers.isEmpty)
        XCTAssertFalse(manager.shareTrack)
        manager.setLayer(.nowPlaying, enabled: true)
        manager.setShareTrack(true)
        XCTAssertNil(manager.scene.publicTrack, "Even new consent cannot resurrect old deck proof")
        XCTAssertTrue(manager.visibleLayers.isEmpty)
        manager.update(selection(expiringAt: 103))
        XCTAssertEqual(manager.visibleLayers, .nowPlaying)
        XCTAssertEqual(manager.scene.publicTrack, track)
    }

    private func composed(
        visual: Bool = false, track: PublicTrack? = nil, seconds: Int? = nil, celebrating: Bool = false
    ) -> PublicScene {
        .composition(AudienceComposition(
            visual: visual, track: track, layout: .fixed, countdown: seconds, celebrating: celebrating
        ))
    }

    private func selection(expiringAt deadline: TimeInterval) -> AudienceFeed.Selection {
        AudienceFeed.Selection(
            layers: [AudienceFeed.Layer(track: track, recording: nil, expiresAt: deadline)], checkedAt: uptime
        )
    }
}
