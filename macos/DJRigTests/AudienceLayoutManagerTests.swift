import CoreGraphics
@testable import DJRig
import XCTest

@MainActor
final class AudienceLayoutManagerTests: XCTestCase {
    func testPromotionAndRestoreUseTheirOwnLayoutButStagingDoesNot() throws {
        let suite = "AudienceLayoutManagerTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        addTeardownBlock {
            UserDefaults().removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let shows = RigShows(store: ShowArchiveStore(directory: directory))
        let audience = AudienceManager(presenter: AudienceRecorder().presenter)
        let rig = RigModel(defaults: defaults, shows: shows, audience: audience)
        defer { rig.audience.shutdown() }
        XCTAssertEqual(rig.audience.layout, .fixed)
        rig.audience.selectLayout(.split)
        try shows.stageComposition(ShowDocument(name: "Different show"))
        XCTAssertEqual(rig.audience.layout, .split)
        try shows.promote()
        XCTAssertEqual(rig.audience.layout, .fixed)

        rig.audience.selectLayout(.follow)
        rig.audience.setTitle(false)
        rig.audience.armPreview()
        rig.audience.setLayer(.visual, enabled: true)
        XCTAssertEqual(rig.audience.visibleLayers, .visual)
        rig.audience.setShareTrack(true)
        let reopened = AudienceManager()
        try reopened.configureLayout(defaults: defaults, revision: XCTUnwrap(shows.liveRevision))
        XCTAssertEqual(reopened.layout, .follow)
        XCTAssertTrue(reopened.showsTitle)
        XCTAssertTrue(reopened.layers.isEmpty)
        XCTAssertFalse(reopened.shareTrack)

        let previous = try XCTUnwrap(shows.revisions.first?.id)
        rig.audience.setShareTrack(false)
        try shows.restore(revision: previous)
        XCTAssertEqual(rig.audience.layout, .split)
        XCTAssertFalse(rig.audience.shareTrack)
        reopened.configureLayout(defaults: defaults, revision: shows.liveRevision)
        XCTAssertEqual(reopened.layout, .split)
        XCTAssertFalse(reopened.shareTrack)

        // The show we just left also retains its own choice when restored.
        let second = try XCTUnwrap(shows.revisions.first?.id)
        try shows.restore(revision: second)
        XCTAssertEqual(rig.audience.layout, .follow)
    }

    func testLegacyNowPlayingAndCustomFieldsRemainSeparateFromConsent() throws {
        let manager = AudienceManager(presenter: AudienceRecorder().presenter)
        defer { manager.shutdown() }
        let track = try PublicTrack(title: "Solstice", artist: "Lagoon", artwork: cover(), deck: 1)
        manager.armPreview()
        manager.setLayer(.nowPlaying, enabled: true)
        manager.update(.text(track))
        XCTAssertEqual(manager.scene, .nowPlaying(track.artworkOnly))
        manager.setShareTrack(true)
        XCTAssertEqual(manager.scene, .nowPlaying(track))

        manager.setTitle(false)
        let artistAndCover = PublicTrack(title: "", artist: track.artist, artwork: track.artwork, deck: 1)
        XCTAssertEqual(manager.scene, .composition(AudienceComposition(
            visual: false, track: artistAndCover, layout: .fixed
        )))
        manager.setArtwork(false)
        XCTAssertEqual(manager.scene.publicTrack, PublicTrack(title: "", artist: "Lagoon", deck: 1))
        manager.setArtist(false)
        XCTAssertEqual(manager.scene, .blackout)
        manager.setTitle(true)
        XCTAssertEqual(manager.scene.publicTrack, PublicTrack(title: "Solstice", artist: "", deck: 1))
    }

    func testNoTrackUsesGeneratedArtworkOnlyWhenAllowedAndVisualIsDisabled() {
        let manager = AudienceManager(presenter: AudienceRecorder().presenter)
        defer { manager.shutdown() }
        manager.armPreview()
        manager.setLayer(.nowPlaying, enabled: true)
        manager.selectLayout(.split)
        manager.setTitle(false)
        XCTAssertEqual(manager.scene, .nowPlaying(nil))

        manager.setArtwork(false)
        XCTAssertEqual(manager.scene, .blackout)
        manager.setLayer(.visual, enabled: true)
        XCTAssertEqual(manager.scene, .visual)
        manager.setArtwork(true)
        XCTAssertEqual(manager.scene, .visual)
    }

    func testTrackExpiryAndRevocationKeepTheVisualProducerEligible() {
        let recorder = AudienceRecorder()
        var uptime: TimeInterval = 10
        let manager = AudienceManager(presenter: recorder.presenter, uptime: { uptime })
        defer { manager.shutdown() }
        let track = PublicTrack(title: "Solstice", artist: "Lagoon", deck: 1)
        manager.armPreview()
        manager.setLayer(.visual, enabled: true)
        manager.setLayer(.nowPlaying, enabled: true)
        manager.setShareTrack(true)
        manager.update(selection([track], expiresAt: 12))
        let composite = PublicScene.composition(AudienceComposition(visual: true, track: track, layout: .fixed))
        XCTAssertEqual(manager.scene, composite)

        uptime = 12
        manager.tick()
        XCTAssertEqual(manager.scene, .visual)
        manager.update(selection([track], expiresAt: 15))
        manager.locked = true
        manager.selectLayout(.split)
        manager.setArtwork(false)
        manager.setTitle(false)
        manager.setArtist(false)
        XCTAssertEqual(manager.scene, composite)
        manager.setShareTrack(false)
        manager.setShareTrack(true)
        XCTAssertFalse(manager.shareTrack)
        XCTAssertEqual(recorder.scenes, [.blackout, .visual, composite, .visual, composite, .visual])

        manager.cutToBlack()
        XCTAssertEqual(recorder.scenes.last, .blackout)
        manager.resume()
        XCTAssertEqual(recorder.scenes.last, .visual)
    }

    func testDominantKeepsActualWeightAndDropsTheIncumbentWhenItDisappears() {
        let manager = AudienceManager(presenter: AudienceRecorder().presenter)
        defer { manager.shutdown() }
        func track(_ deck: Int, _ weight: Double) -> PublicTrack {
            PublicTrack(title: "Track \(deck)", artist: "Artist", weight: weight, deck: deck, lineFader: 0.9)
        }
        manager.armPreview()
        manager.setLayer(.nowPlaying, enabled: true)
        manager.selectLayout(.dominant)
        manager.setShareTrack(true)
        manager.update(selection([track(2, 0.5), track(1, 0.5), track(4, 0.4), track(3, 0.3)]))
        XCTAssertEqual(manager.scene.publicTrack, track(1, 0.5))

        manager.update(selection([track(1, 0.50), track(2, 0.55)]))
        XCTAssertEqual(manager.scene.publicTrack, track(1, 0.50))
        manager.update(selection([track(1, 0.45), track(2, 0.52)]))
        XCTAssertEqual(manager.scene.publicTrack, track(2, 0.52))
        manager.update(selection([track(1, 0.52), track(2, 0.50)]))
        XCTAssertEqual(manager.scene.publicTrack, track(2, 0.50))
        manager.update(selection([track(1, 0.46)]))
        XCTAssertEqual(manager.scene.publicTrack, track(1, 0.46))
        manager.update(selection([track(1, 0.47), track(2, 0.49)]))
        XCTAssertEqual(manager.scene.publicTrack, track(1, 0.47))
    }

    func testLossRevokesSharingAndClearsTheComposedTrackBeforeRearm() throws {
        let manager = AudienceManager(presenter: AudienceRecorder().presenter)
        defer { manager.shutdown() }
        let track = try PublicTrack(title: "Solstice", artist: "Lagoon", artwork: cover(), deck: 1)
        manager.armPreview()
        manager.setLayer(.nowPlaying, enabled: true)
        manager.selectLayout(.follow)
        manager.setLayer(.visual, enabled: true)
        manager.setShareTrack(true)
        manager.update(.text(track))
        XCTAssertEqual(manager.scene.publicTrack, track)

        manager.outputLost()
        XCTAssertFalse(manager.armed)
        XCTAssertFalse(manager.shareTrack)
        XCTAssertEqual(manager.scene, .blackout)
        manager.armPreview()
        manager.setLayer(.visual, enabled: true)
        manager.setLayer(.nowPlaying, enabled: true)
        manager.setShareTrack(true)
        XCTAssertEqual(manager.scene, .visual)
    }

    private func selection(_ tracks: [PublicTrack], expiresAt: TimeInterval = .infinity) -> AudienceFeed.Selection {
        AudienceFeed.Selection(
            layers: tracks.map { AudienceFeed.Layer(track: $0, recording: nil, expiresAt: expiresAt) }, checkedAt: 0
        )
    }

    private func cover() throws -> CGImage {
        let context = CGContext(
            data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        return try XCTUnwrap(context?.makeImage())
    }
}
