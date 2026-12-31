@testable import DJRig
import XCTest

@MainActor
final class AudienceLayerEdgeTests: XCTestCase {
    func testUnavailableCountdownDoesNotPreventNeutralArtwork() {
        let recorder = AudienceRecorder()
        let manager = AudienceManager(
            now: { Date(timeIntervalSince1970: 1_798_761_600 - 8 * 24 * 3600) }, presenter: recorder.presenter
        )
        defer { manager.shutdown() }
        manager.timeZoneText = "UTC"
        manager.applySchedule()
        manager.armPreview()
        manager.setLayer(.countdown, enabled: true)
        manager.setLayer(.nowPlaying, enabled: true)
        XCTAssertEqual(recorder.scenes.last, .nowPlaying(nil))
        XCTAssertTrue(manager.visibleLayers.isEmpty)

        let track = PublicTrack(title: "Approved title", artist: "Approved artist")
        manager.update(.text(track))
        manager.setShareTrack(true)
        XCTAssertEqual(recorder.scenes.last, .nowPlaying(track))
        manager.setTitle(false)
        manager.setArtist(false)
        XCTAssertEqual(recorder.scenes.last, .nowPlaying(nil))
        XCTAssertTrue(manager.visibleLayers.isEmpty)

        manager.setLayer(.visual, enabled: true)
        XCTAssertEqual(recorder.scenes.last, .visual)
        manager.setLayer(.visual, enabled: false)
        manager.setArtwork(false)
        XCTAssertEqual(recorder.scenes.last, .blackout)
    }

    func testPlaceholderCannotAuthorizeRelayToOtherwiseEligibleReceiver() throws {
        if #unavailable(macOS 14.2) {
            throw XCTSkip("Master audio relay requires macOS 14.2")
        }
        let manager = makeRelayManager(backend: relayTestBackend())
        defer { manager.shutdown() }
        XCTAssertNotNil(manager.relayRequest)
        manager.setLayer(.nowPlaying, enabled: true)
        manager.setLayer(.visual, enabled: false)
        XCTAssertEqual(manager.scene, .nowPlaying(nil))
        XCTAssertNil(manager.relayRequest)
    }

    func testLayerEditsRetireStaleStatusButKeepRehearsalAndBlackoutMessages() throws {
        let recorder = AudienceRecorder()
        var now = Date(timeIntervalSince1970: 1_798_761_590)
        let manager = AudienceManager(now: { now }, presenter: recorder.presenter)
        defer { manager.shutdown() }
        manager.armPreview()
        manager.safe()
        let safeStatus = manager.status
        manager.setLayer(.visual, enabled: true)
        XCTAssertNotEqual(manager.status, safeStatus)
        XCTAssertEqual(recorder.scenes.last, .visual)

        manager.toggleRehearsal()
        let target = try XCTUnwrap(manager.rehearsalTarget)
        let rehearsalStatus = manager.status
        XCTAssertTrue(rehearsalStatus.contains("All layers will turn off"))
        manager.setLayer(.nowPlaying, enabled: true)
        XCTAssertEqual(manager.status, rehearsalStatus)
        manager.cutToBlack()
        let cutStatus = manager.status
        manager.setLayer(.visual, enabled: false)
        XCTAssertEqual(manager.status, cutStatus)

        now = target.addingTimeInterval(AudienceClock.celebrationSeconds)
        manager.tick()
        XCTAssertTrue(manager.status.contains("All layers are off"))
        XCTAssertTrue(manager.cutActive)
        XCTAssertTrue(manager.layers.isEmpty)
        manager.resume()
        XCTAssertEqual(recorder.scenes.last, .blackout)
    }

    func testOpenFailureSignalClearsWhenPreviewRetrySucceeds() {
        var canOpen = false
        let presenter = AudiencePresenter(open: { _ in canOpen }, present: { _ in }, close: {}, failure: { "Refused" })
        let manager = AudienceManager(presenter: presenter)
        defer { manager.shutdown() }
        manager.armPreview()
        XCTAssertTrue(manager.openFailed)
        XCTAssertFalse(manager.armed)
        canOpen = true
        manager.armPreview()
        XCTAssertTrue(manager.armed)
        XCTAssertFalse(manager.openFailed)
    }
}
