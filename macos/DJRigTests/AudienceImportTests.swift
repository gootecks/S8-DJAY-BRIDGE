import AppKit
@testable import DJRig
import XCTest

extension AudienceCaptureTests {
    func feedForDeckB() throws -> RigFeedState {
        var feed = RigFeedState(phase: .open)
        try receive(rigSource(1, at: 5000), in: &feed, at: 5000)
        for (offset, deck) in [1, 3, 4].enumerated() {
            let empty = rigDeck(UInt64(offset + 2), at: 5000, deck: deck, with: [
                "state": "unloaded", "loaded": false, "playing": false
            ])
            try receive(empty, in: &feed, at: 5000)
        }
        return feed
    }

    func testOnAirLoadGainsCoverWhenIdentityArrivesWithoutReloading() async throws {
        let playback = fixturePlayback()
        var uptime = 10.0
        let recorder = AudienceRecorder()
        let manager = AudienceManager(presenter: recorder.presenter, playback: playback, uptime: { uptime })
        defer { manager.shutdown() }
        manager.armPreview()
        manager.setLayer(.nowPlaying, enabled: true)

        var feed = try feedForDeckB()
        let coach: [String: Any] = ["schema": "coach/1", "line_fader": 1, "crossfader": 0.5]
        var deck = rigDeck(5, at: 5000, deck: 2, with: [
            "title": "Solstice", "artist": "Arc", "coach": coach, "identity": "unmatched"
        ])
        try receive(deck, in: &feed, at: 5000)
        try manager.update(selection(in: feed, at: 5000, sampledAt: uptime))
        XCTAssertEqual(manager.scene, .nowPlaying(nil))

        // Only identity changes on the same playing load; no eject, restart or text opt-in.
        deck["sequence"] = 6
        deck["published_monotonic_ms"] = 5100
        deck["identity"] = "resolved"
        deck["track_id"] = "Solstice"
        uptime = 10.1
        try receive(deck, in: &feed, at: 5100)
        try manager.update(selection(in: feed, at: 5100, sampledAt: uptime))
        try await XCTUnwrap(playback.pending(for: 2)).value
        manager.tick()

        let scene = try XCTUnwrap(recorder.scenes.last)
        let cover = try XCTUnwrap(scene.publicTrack?.artwork)
        XCTAssertEqual(scene, .nowPlaying(PublicTrack(title: "", artist: "", artwork: cover, deck: 2)))
        XCTAssertTrue(AudienceArtCopy.lines(for: scene).isEmpty)
        manager.setShareTrack(true)
        XCTAssertTrue(recorder.scenes.last?.publicTrack?.artwork === cover)
        XCTAssertEqual(AudienceArtCopy.lines(for: manager.scene), ["NOW PLAYING", "Solstice", "Arc"])
    }

    func testAmbiguousReplacementCannotShowCoverAndConfirmedFileMayHaveNone() async throws {
        _ = try XCTUnwrap(Self.fixtureURL("Night"), "Exercise a real local file without embedded artwork")
        let playback = fixturePlayback()
        var feed = try feedForDeckB()
        let coach: [String: Any] = ["schema": "coach/1", "line_fader": 1, "crossfader": 0.5]
        let solstice = rigDeck(5, at: 5000, deck: 2, with: [
            "title": "Solstice", "artist": "Arc", "coach": coach, "identity": "resolved", "track_id": "Solstice"
        ])
        try receive(solstice, in: &feed, at: 5000)
        try playback.update(selection(in: feed, at: 5000, sampledAt: 10))
        await playback.pending(for: 2)?.value
        XCTAssertNotNil(playback.current(sharing: false, at: 10)?.artwork)

        var night = rigDeck(6, at: 5100, deck: 2, with: [
            "title": "Night", "artist": "Vale", "coach": coach, "load_generation": 2,
            "identity": "ambiguous"
        ])
        try receive(night, in: &feed, at: 5100)
        try playback.update(selection(in: feed, at: 5100, sampledAt: 10.1))
        await playback.pending(for: 2)?.value
        XCTAssertNil(playback.current(sharing: false, at: 10.1))

        var late = solstice
        late["sequence"] = 7
        late["published_monotonic_ms"] = 5200
        try receive(late, in: &feed, at: 5200)
        try playback.update(selection(in: feed, at: 5200, sampledAt: 10.2))
        await playback.pending(for: 2)?.value
        XCTAssertNil(playback.current(sharing: false, at: 10.2))
        let textOnly = PublicTrack(title: "Night", artist: "Vale", deck: 2)
        XCTAssertEqual(playback.current(sharing: true, at: 10.2), textOnly)

        night["sequence"] = 8
        night["published_monotonic_ms"] = 5300
        night["identity"] = "resolved"
        night["track_id"] = "Night"
        try receive(night, in: &feed, at: 5300)
        try playback.update(selection(in: feed, at: 5300, sampledAt: 10.3))
        try await XCTUnwrap(playback.pending(for: 2)).value
        XCTAssertNil(playback.current(sharing: false, at: 10.3))
        XCTAssertEqual(playback.current(sharing: true, at: 10.3), textOnly)
    }

    func testDuplicateRevokesCoverOnTheSamePlayingLoad() async throws {
        let playback = fixturePlayback()
        var feed = try feedForDeckB()
        let coach: [String: Any] = ["schema": "coach/1", "line_fader": 1, "crossfader": 0.5]
        var row = rigDeck(5, at: 5000, deck: 2, with: [
            "title": "Solstice", "artist": "Arc", "coach": coach, "identity": "resolved", "track_id": "Solstice"
        ])
        try receive(row, in: &feed, at: 5000)
        try playback.update(selection(in: feed, at: 5000, sampledAt: 10))
        try await XCTUnwrap(playback.pending(for: 2)).value
        XCTAssertNotNil(playback.current(sharing: false, at: 10)?.artwork)

        row["sequence"] = 6
        row["published_monotonic_ms"] = 5100
        row["identity"] = "ambiguous"
        row["track_id"] = NSNull()
        try receive(row, in: &feed, at: 5100)
        try playback.update(selection(in: feed, at: 5100, sampledAt: 10.1))
        XCTAssertNil(playback.current(sharing: false, at: 10.1))
        let textOnly = PublicTrack(title: "Solstice", artist: "Arc", deck: 2)
        XCTAssertEqual(playback.current(sharing: true, at: 10.1), textOnly)
    }
}
