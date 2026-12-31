import AppKit
@testable import DJRig
import XCTest

extension AudienceCaptureTests {
    /// Short silent M4As with original geometric covers. Only the file lookup is substituted;
    /// the deck-state decoder, mix gate, embedded reader and preview window are the app's.
    private func fixturePlayback() -> AudiencePlayback {
        AudiencePlayback { id in
            guard let url = Bundle.module.url(
                forResource: id, withExtension: "m4a", subdirectory: "Fixtures/Audience"
            ) else { return nil }
            return await AudienceCover.embedded(in: url)
        }
    }

    private func receive(_ record: [String: Any], in feed: inout RigFeedState, at time: Double) throws {
        let data = try JSONSerialization.data(withJSONObject: record)
        try feed.receive(HubFrame.makeDecoder().decode(HubFrame.self, from: data), at: time)
    }

    private func selection(in feed: RigFeedState, at time: Double) throws -> AudienceFeed.Selection {
        let now = ProcessInfo.processInfo.systemUptime
        return try XCTUnwrap(AudienceFeed.selection(readout: feed.snapshot(at: time), sampledAt: now, now: now))
    }

    private func selection(onAir: Int, second: String = "Solstice") throws -> AudienceFeed.Selection {
        var feed = RigFeedState(phase: .open)
        try receive(rigSource(1, at: 5000), in: &feed, at: 5000)
        for deck in 1 ... 4 {
            let title = deck == 1 ? "Lagoon" : second
            let coach: [String: Any] = [
                "schema": "coach/1", "audible": deck == onAir, "line_fader": deck == onAir ? 1 : 0, "vocals": 1
            ]
            let fields: [String: Any] = deck <= 2 ? [
                "title": title, "artist": deck == 1 ? "Tide" : "Arc", "playing_source": "inferred",
                "identity": "resolved", "track_id": title, "coach": coach
            ] : ["state": "unloaded", "loaded": false, "playing": false]
            try receive(rigDeck(UInt64(deck + 1), at: 5000, deck: deck, with: fields), in: &feed, at: 5000)
        }
        return try selection(in: feed, at: 5000)
    }

    private func previewOutput(capture: @escaping (NSWindow) -> Void) -> AudienceOutput {
        AudienceOutput(orderWindow: { window in
            window.alphaValue = 0
            window.ignoresMouseEvents = true
            window.sharingType = .none
            window.orderBack(nil)
            capture(window)
        })
    }

    private func nextFrame(in window: NSWindow, after previous: Data?) async throws -> OperatorImage {
        let deadline = ContinuousClock.now + .seconds(2)
        repeat {
            await Task.yield()
            CATransaction.flush()
            let frame = try publicFrame(in: window)
            guard !isBlack(frame), let data = frame.representation(using: .png, properties: [:]),
                  data != previous else { continue }
            return OperatorImage(data: data, colors: OperatorHost.colorCount(frame))
        } while ContinuousClock.now < deadline
        throw NSError(domain: "AudienceCapture", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "No updated preview frame"
        ])
    }

    private func assertFallbackArtwork(in frame: OperatorImage) throws {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: frame.data))
        // In the wide preview the artwork is left of the text; a black backdrop or text alone cannot color this spot.
        let art = try XCTUnwrap(bitmap.colorAt(x: bitmap.pixelsWide / 5, y: bitmap.pixelsHigh / 2))
        let color = try XCTUnwrap(art.usingColorSpace(.deviceRGB))
        XCTAssertGreaterThan(
            color.saturationComponent, 0.15, "the preview needs artwork even without an embedded cover"
        )
    }

    func testNowPlayingPreviewSwitchesArtAndWithdrawsText() async throws {
        _ = NSApplication.shared
        var preview: NSWindow?
        let playback = fixturePlayback()
        let manager = AudienceManager(output: previewOutput { preview = $0 }, playback: playback)
        defer { manager.shutdown() }
        manager.armPreview()
        manager.selectMode(.nowPlaying)
        let window = try XCTUnwrap(preview)
        let captures = OperatorOutput()
        var previous: Data?
        func capture(_ name: String) async throws -> Data {
            let frame = try await nextFrame(in: window, after: previous)
            previous = frame.data
            try captures.save(frame, named: name)
            return frame.data
        }
        try manager.update(selection(onAir: 1))
        await playback.pending?.value
        manager.tick()
        XCTAssertEqual(AudienceArtCopy.lines(for: manager.scene), [])
        let art = try await capture("cover-only")
        manager.setShareTrack(true)
        XCTAssertEqual(AudienceArtCopy.lines(for: manager.scene), ["NOW PLAYING", "Lagoon", "Tide"])
        let first = try await capture("lagoon")
        XCTAssertNotEqual(first, art)
        manager.setShareTrack(false)
        XCTAssertEqual(AudienceArtCopy.lines(for: manager.scene), [])
        let revoked = try await capture("revoked")
        XCTAssertEqual(revoked, art)
        try manager.update(selection(onAir: 2))
        XCTAssertNil(playback.current(sharing: false), "old pixels must leave before the next lookup finishes")
        await playback.pending?.value
        manager.setShareTrack(true)
        XCTAssertEqual(AudienceArtCopy.lines(for: manager.scene), ["NOW PLAYING", "Solstice", "Arc"])
        XCTAssertNotNil(playback.current(sharing: false)?.artwork)
        let second = try await capture("solstice")
        XCTAssertNotEqual(second, first)
        manager.disarm()
        XCTAssertFalse(manager.shareTrack)
        XCTAssertNil(playback.current(sharing: true))
        try captures.finish()
    }

    func testFreshDeckBLoadImmediatelyReplacesArtWithCurrentMetadata() async throws {
        _ = NSApplication.shared
        var preview: NSWindow?
        let playback = fixturePlayback()
        let manager = AudienceManager(output: previewOutput { preview = $0 }, playback: playback)
        defer { manager.shutdown() }
        manager.armPreview()
        manager.selectMode(.nowPlaying)
        manager.setShareTrack(true)
        let window = try XCTUnwrap(preview)

        var feed = RigFeedState(phase: .open)
        try receive(rigSource(1, at: 5000), in: &feed, at: 5000)
        for (offset, deck) in [1, 3, 4].enumerated() {
            let empty = rigDeck(UInt64(offset + 2), at: 5000, deck: deck, with: [
                "state": "unloaded", "loaded": false, "playing": false
            ])
            try receive(empty, in: &feed, at: 5000)
        }
        let coach: [String: Any] = ["schema": "coach/1", "audible": true, "line_fader": 0.8]
        let solstice = rigDeck(5, at: 5000, deck: 2, with: [
            "title": "Solstice", "artist": "Arc", "coach": coach,
            "playing_source": "inferred", "identity": "resolved", "track_id": "Solstice"
        ])
        try receive(solstice, in: &feed, at: 5000)
        try manager.update(selection(in: feed, at: 5000))
        await playback.pending?.value
        manager.tick()
        let cover = try XCTUnwrap(playback.current(sharing: true)?.artwork)
        XCTAssertEqual(manager.scene, .nowPlaying(PublicTrack(title: "Solstice", artist: "Arc", artwork: cover)))

        var night = rigDeck(6, at: 5100, deck: 2, with: [
            "title": "Night", "load_generation": 2, "coach": coach, "playing_source": "inferred", "identity": "missing"
        ])
        night["artist"] = nil
        try receive(night, in: &feed, at: 5100)
        try manager.update(selection(in: feed, at: 5100))
        XCTAssertEqual(manager.scene, .nowPlaying(PublicTrack(title: "Night", artist: "")))
        XCTAssertNil(playback.current(sharing: false), "Solstice artwork must not survive the load even with text off")

        night["sequence"] = 7
        night["published_monotonic_ms"] = 5200
        night["artist"] = "Vale"
        try receive(night, in: &feed, at: 5200)
        try manager.update(selection(in: feed, at: 5200))
        XCTAssertEqual(manager.scene, .nowPlaying(PublicTrack(title: "Night", artist: "Vale")))
        let fallback = try await nextFrame(in: window, after: nil)
        try assertFallbackArtwork(in: fallback)
        manager.setShareTrack(false)
        XCTAssertEqual(manager.scene, .nowPlaying(nil))
        let captures = OperatorOutput()
        try captures.save(fallback, named: "night-fallback")
        try captures.finish()
    }

    func testStaleEvidenceRevokesArtworkAndText() async throws {
        let playback = fixturePlayback()
        let manager = AudienceManager(presenter: AudienceRecorder().presenter, playback: playback)
        defer { manager.shutdown() }
        manager.armPreview()
        manager.selectMode(.nowPlaying)
        manager.setShareTrack(true)
        let live = try selection(onAir: 1)
        manager.update(live)
        await playback.pending?.value
        manager.tick()
        XCTAssertNotNil(playback.current(sharing: true)?.artwork)
        XCTAssertNil(playback.current(sharing: true, at: live.expiresAt))
        manager.tick()
        XCTAssertEqual(manager.scene, .nowPlaying(nil))
    }

    func testLateCoverCannotRestoreAnOldDeckOrAStoppedSession() async throws {
        let playback = fixturePlayback()
        let first = try selection(onAir: 1)
        playback.update(first)
        let old = try XCTUnwrap(playback.pending)
        try playback.update(selection(onAir: 2, second: "Night"))
        await old.value
        await playback.pending?.value
        XCTAssertEqual(playback.current(sharing: true), PublicTrack(title: "Night", artist: "Arc"))
        playback.update(first)
        let stopped = try XCTUnwrap(playback.pending)
        playback.update(nil)
        await stopped.value
        XCTAssertNil(playback.current(sharing: true))
    }
}
