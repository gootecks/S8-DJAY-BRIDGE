import AppKit
@testable import DJRig
import XCTest

@MainActor
private final class AudienceCoverGate {
    private var continuation: CheckedContinuation<Void, Never>?

    func suspend(signal: AsyncStream<Void>.Continuation) async {
        await withCheckedContinuation {
            continuation = $0
            signal.yield(())
        }
    }

    func resume() {
        continuation?.resume()
        continuation = nil
    }
}

extension AudienceCaptureTests {
    /// Short silent M4As with original geometric covers. Only the file lookup is substituted;
    /// the deck-state decoder, mix gate, embedded reader and preview window are the app's.
    private func fixturePlayback() -> AudiencePlayback {
        AudiencePlayback { await AudienceCaptureTests.fixtureCover($0) }
    }

    private nonisolated static func fixtureCover(_ id: String) async -> CGImage? {
        guard let url = Bundle.module.url(
            forResource: id, withExtension: "m4a", subdirectory: "Fixtures/Audience"
        ) else { return nil }
        return await AudienceCover.embedded(in: url)
    }

    private func receive(_ record: [String: Any], in feed: inout RigFeedState, at time: Double) throws {
        let data = try JSONSerialization.data(withJSONObject: record)
        try feed.receive(HubFrame.makeDecoder().decode(HubFrame.self, from: data), at: time)
    }

    private func selection(
        in feed: RigFeedState, at time: Double, sampledAt: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) throws -> AudienceFeed.Selection {
        try XCTUnwrap(AudienceFeed.selection(
            readout: feed.snapshot(at: time), sampledAt: sampledAt, now: sampledAt, routes: [1: .left, 2: .right]
        ))
    }

    private func selection(onAir: Int, second: String = "Solstice") throws -> AudienceFeed.Selection {
        var feed = RigFeedState(phase: .open)
        try receive(rigSource(1, at: 5000), in: &feed, at: 5000)
        for deck in 1 ... 4 {
            let title = deck == 1 ? "Lagoon" : second
            let coach: [String: Any] = [
                "schema": "coach/1", "audible": deck == onAir, "line_fader": deck == onAir ? 1 : 0,
                "vocals": 1, "crossfader": 0.5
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
        // Deck B occupies the top-right tile. Sample its cover, not the text or the gutter.
        let art = try XCTUnwrap(bitmap.colorAt(x: bitmap.pixelsWide * 3 / 5, y: bitmap.pixelsHigh / 4))
        let color = try XCTUnwrap(art.usingColorSpace(.deviceRGB))
        XCTAssertGreaterThan(
            color.saturationComponent, 0.15, "the preview needs artwork even without an embedded cover"
        )
    }

    func testRidingFadersKeepsTheOtherDeckVisibleUntilTheNextFrame() throws {
        _ = NSApplication.shared
        var preview: NSWindow?
        let manager = AudienceManager(output: previewOutput { preview = $0 })
        defer { manager.shutdown() }
        manager.armPreview()
        manager.setLayer(.nowPlaying, enabled: true)
        manager.setShareTrack(true)
        let window = try XCTUnwrap(preview)

        func mix(_ left: Double, _ right: Double) {
            let layers = [left, right].enumerated().compactMap { index, weight -> AudienceFeed.Layer? in
                guard weight > 0 else { return nil }
                let track = PublicTrack(title: "Song \(index)", artist: "Test", weight: weight, deck: index + 1)
                return AudienceFeed.Layer(track: track, recording: nil, expiresAt: .infinity)
            }
            manager.update(AudienceFeed.Selection(layers: layers, checkedAt: 0))
        }

        mix(1, 1)
        let full = try XCTUnwrap(waitForPublicFrame(in: window))
        for left in [true, false] {
            var previous = full
            for level in [0.8, 0.3, 0.0, 1.0] {
                mix(left ? level : 1, left ? 1 : level)
                // Inspect the swap synchronously: waiting for the renderer would miss the flash.
                let frame = try publicFrame(in: window)
                let steady = try coverBrightness(frame, left: !left)
                XCTAssertGreaterThan(steady, 0.1, "the steady deck went black at \(level)")
                if level == 0 {
                    XCTAssertEqual(try coverBrightness(frame, left: left), 0)
                }
                previous = try XCTUnwrap(waitForPublicFrame(in: window, differentFrom: previous))
                let settled = try XCTUnwrap(NSBitmapImageRep(data: previous))
                XCTAssertEqual(try coverBrightness(settled, left: !left), steady, accuracy: 0.01)
            }
            XCTAssertEqual(previous, full)
        }
        manager.setShareTrack(false)
        XCTAssertTrue(try isBlack(publicFrame(in: window)), "revocation cannot wait for a render")
    }

    private func coverBrightness(_ frame: NSBitmapImageRep, left: Bool) throws -> CGFloat {
        let column = frame.pixelsWide * (left ? 1 : 6) / 10
        let pixel = try XCTUnwrap(frame.colorAt(x: column, y: frame.pixelsHigh / 4))
        return try XCTUnwrap(pixel.usingColorSpace(.deviceRGB)).brightnessComponent
    }

    func testNowPlayingPreviewSwitchesArtAndWithdrawsText() async throws {
        _ = NSApplication.shared
        var preview: NSWindow?
        let playback = fixturePlayback()
        let manager = AudienceManager(output: previewOutput { preview = $0 }, playback: playback)
        defer { manager.shutdown() }
        manager.armPreview()
        manager.setLayer(.nowPlaying, enabled: true)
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
        await playback.pending(for: 1)?.value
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
        await playback.pending(for: 2)?.value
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

    private func feedForDeckB() throws -> RigFeedState {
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

    func testFreshDeckBLoadImmediatelyReplacesArtWithCurrentMetadata() async throws {
        _ = NSApplication.shared
        var preview: NSWindow?
        let playback = fixturePlayback()
        let manager = AudienceManager(output: previewOutput { preview = $0 }, playback: playback)
        defer { manager.shutdown() }
        manager.armPreview()
        manager.setLayer(.nowPlaying, enabled: true)
        manager.setShareTrack(true)
        let window = try XCTUnwrap(preview)

        var feed = try feedForDeckB()
        let coach: [String: Any] = ["schema": "coach/1", "audible": true, "line_fader": 0.8, "crossfader": 0.5]
        let solstice = rigDeck(5, at: 5000, deck: 2, with: [
            "title": "Solstice", "artist": "Arc", "coach": coach,
            "playing_source": "inferred", "identity": "resolved", "track_id": "Solstice"
        ])
        try receive(solstice, in: &feed, at: 5000)
        try manager.update(selection(in: feed, at: 5000))
        await playback.pending(for: 2)?.value
        manager.tick()
        let cover = try XCTUnwrap(playback.current(sharing: true)?.artwork)
        XCTAssertEqual(manager.scene, .nowPlaying(PublicTrack(
            title: "Solstice", artist: "Arc", artwork: cover, weight: 0.8, deck: 2, lineFader: 0.8
        )))

        var night = rigDeck(6, at: 5100, deck: 2, with: [
            "title": "Night", "load_generation": 2, "coach": coach, "playing_source": "inferred", "identity": "missing"
        ])
        night["artist"] = nil
        try receive(night, in: &feed, at: 5100)
        try manager.update(selection(in: feed, at: 5100))
        XCTAssertEqual(manager.scene, .nowPlaying(
            PublicTrack(title: "Night", artist: "", weight: 0.8, deck: 2, lineFader: 0.8)
        ))
        XCTAssertNil(playback.current(sharing: false), "Solstice artwork must not survive the load even with text off")

        night["sequence"] = 7
        night["published_monotonic_ms"] = 5200
        night["artist"] = "Vale"
        try receive(night, in: &feed, at: 5200)
        try manager.update(selection(in: feed, at: 5200))
        XCTAssertEqual(manager.scene, .nowPlaying(
            PublicTrack(title: "Night", artist: "Vale", weight: 0.8, deck: 2, lineFader: 0.8)
        ))
        let fallback = try await nextFrame(in: window, after: nil)
        try assertFallbackArtwork(in: fallback)
        manager.setShareTrack(false)
        XCTAssertEqual(manager.scene, .nowPlaying(nil))
        let captures = OperatorOutput()
        try captures.save(fallback, named: "night-fallback")
        try captures.finish()
    }

    func testStaleEvidenceRevokesArtworkAndTextWithoutDisablingTheLayer() async throws {
        let playback = fixturePlayback()
        let live = try selection(onAir: 1)
        var uptime = live.checkedAt
        let manager = AudienceManager(
            presenter: AudienceRecorder().presenter, playback: playback, uptime: { uptime }
        )
        defer { manager.shutdown() }
        manager.armPreview()
        manager.setLayer(.nowPlaying, enabled: true)
        manager.setShareTrack(true)
        manager.update(live)
        await playback.pending(for: 1)?.value
        manager.tick()
        XCTAssertNotNil(manager.scene.publicTrack?.artwork)
        XCTAssertEqual(manager.visibleLayers, .nowPlaying)
        uptime = try XCTUnwrap(live.layers.first?.expiresAt)
        manager.tick()
        XCTAssertEqual(manager.scene, .nowPlaying(nil))
        XCTAssertEqual(manager.layers, .nowPlaying)
        XCTAssertTrue(manager.visibleLayers.isEmpty)
    }

    func testBlendPreservesArtworkAndWeightsIndependentlyOfSharingAndExpiry() async throws {
        let playback = fixturePlayback()
        var feed = RigFeedState(phase: .open)
        try receive(rigSource(1, at: 5000), in: &feed, at: 5000)
        let left: [String: Any] = ["schema": "coach/1", "line_fader": 0.6, "crossfader": 0.5]
        let right: [String: Any] = ["schema": "coach/1", "line_fader": 0.8, "crossfader": 0.5]
        try receive(rigDeck(2, at: 5000, deck: 1, with: [
            "title": "Lagoon", "identity": "resolved", "track_id": "Lagoon", "coach": left
        ]), in: &feed, at: 5000)
        try receive(rigDeck(3, at: 5500, deck: 2, with: [
            "title": "Solstice", "identity": "resolved", "track_id": "Solstice", "coach": right
        ]), in: &feed, at: 5500)
        try playback.update(selection(in: feed, at: 5500, sampledAt: 10.5))
        await playback.pending(for: 1)?.value
        await playback.pending(for: 2)?.value

        let blend = try XCTUnwrap(playback.current(sharing: true, at: 10.5))
        let second = try XCTUnwrap(blend.companions.first)
        let leftCover = try XCTUnwrap(blend.artwork)
        let rightCover = try XCTUnwrap(second.artwork)
        XCTAssertFalse(leftCover === rightCover)
        XCTAssertEqual(blend.title, "Lagoon")
        XCTAssertEqual(second.title, "Solstice")
        XCTAssertEqual([blend.deck, second.deck], [1, 2])
        XCTAssertEqual([blend.weight, second.weight], [0.6, 0.8])

        let privateBlend = try XCTUnwrap(playback.current(sharing: false, at: 10.5))
        XCTAssertEqual(privateBlend, PublicTrack(
            title: "", artist: "", artwork: leftCover, weight: 0.6, deck: 1, lineFader: 0.6,
            companions: [PublicTrack(title: "", artist: "", artwork: rightCover, weight: 0.8, deck: 2, lineFader: 0.8)]
        ))
        XCTAssertEqual(AudienceFeed.clean(track: privateBlend, limit: 80), privateBlend)

        let surviving = try XCTUnwrap(playback.current(sharing: true, at: 11))
        XCTAssertEqual(surviving, second)
        XCTAssertNil(playback.current(sharing: false, at: 11.5))
    }

    func testSameArtistReloadPreservesOtherDeckCoverButWithdrawsReplacedCover() async throws {
        let playback = fixturePlayback()
        var feed = RigFeedState(phase: .open)
        try receive(rigSource(1, at: 5000), in: &feed, at: 5000)
        let coach: [String: Any] = ["schema": "coach/1", "line_fader": 1, "crossfader": 0.5]
        for (deck, title) in [(1, "Lagoon"), (2, "Solstice")] {
            try receive(rigDeck(UInt64(deck + 1), at: 5000, deck: deck, with: [
                "title": title, "identity": "resolved", "track_id": title, "coach": coach
            ]), in: &feed, at: 5000)
        }
        try playback.update(selection(in: feed, at: 5000, sampledAt: 10))
        await playback.pending(for: 1)?.value
        await playback.pending(for: 2)?.value
        let original = try XCTUnwrap(playback.current(sharing: true, at: 10))
        let otherCover = try XCTUnwrap(original.companions.first?.artwork)

        try receive(rigDeck(4, at: 5100, deck: 1, with: [
            "title": "Lagoon", "identity": "resolved", "track_id": "Lagoon", "coach": coach, "load_generation": 2
        ]), in: &feed, at: 5100)
        try playback.update(selection(in: feed, at: 5100, sampledAt: 10.1))
        let refreshed = try XCTUnwrap(playback.current(sharing: true, at: 10.1))
        XCTAssertEqual(refreshed.title, original.title)
        XCTAssertEqual(refreshed.artist, original.artist)
        XCTAssertNil(refreshed.artwork, "same text and ID do not make the old generation's pixels current")
        XCTAssertTrue(refreshed.companions.first?.artwork === otherCover)
        XCTAssertEqual(playback.current(sharing: false, at: 10.1)?.deck, 2)
        await playback.pending(for: 1)?.value
        XCTAssertNotNil(playback.current(sharing: true, at: 10.1)?.artwork)
    }

    func testLateCoverCannotRestoreAnOldDeckOrAStoppedSession() async throws {
        let fixture = await AudienceCaptureTests.fixtureCover("Lagoon")
        let cover = try XCTUnwrap(fixture)
        let gate = AudienceCoverGate()
        let (starts, signal) = AsyncStream<Void>.makeStream()
        var start = starts.makeAsyncIterator()
        let playback = AudiencePlayback { id in
            guard id == "Lagoon" else { return nil }
            // This loader deliberately returns old pixels even after cancellation.
            await gate.suspend(signal: signal)
            return cover
        }
        let first = try selection(onAir: 1)
        let second = try selection(onAir: 2, second: "Night")
        playback.update(first)
        let old = try XCTUnwrap(playback.pending(for: 1))
        _ = await start.next()
        playback.update(second)
        gate.resume()
        await old.value
        await playback.pending(for: 2)?.value
        XCTAssertEqual(
            playback.current(sharing: true, at: second.checkedAt), PublicTrack(title: "Night", artist: "Arc", deck: 2)
        )
        playback.update(first)
        let stopped = try XCTUnwrap(playback.pending(for: 1))
        _ = await start.next()
        playback.update(nil)
        gate.resume()
        await stopped.value
        XCTAssertNil(playback.current(sharing: true))
    }

    func testRapidSwitchBackCannotRestoreAnEarlierCoverForTheSameRecording() async throws {
        let image = await AudienceCaptureTests.fixtureCover("Lagoon")
        let cover = try XCTUnwrap(image)
        let gate = AudienceCoverGate()
        let (starts, signal) = AsyncStream<Void>.makeStream()
        var start = starts.makeAsyncIterator()
        let playback = AudiencePlayback { id in
            guard id == "Lagoon" else { return nil }
            await gate.suspend(signal: signal)
            return cover
        }
        let first = try selection(onAir: 1)
        let second = try selection(onAir: 2, second: "Night")
        playback.update(first)
        let earlier = try XCTUnwrap(playback.pending(for: 1))
        _ = await start.next()
        playback.update(second)
        XCTAssertEqual(playback.current(sharing: true, at: second.checkedAt)?.title, "Night")

        // A returning before the earlier lookup completes must start a fresh request, even for the same identity.
        let returning = AudienceFeed.Selection(layers: first.layers, checkedAt: second.checkedAt)
        gate.resume()
        playback.update(returning)
        let latest = try XCTUnwrap(playback.pending(for: 1))
        await earlier.value
        XCTAssertEqual(playback.current(sharing: true, at: returning.checkedAt)?.title, "Lagoon")
        XCTAssertNil(playback.current(sharing: true, at: returning.checkedAt)?.artwork)
        _ = await start.next()
        gate.resume()
        await latest.value
        XCTAssertTrue(playback.current(sharing: false, at: returning.checkedAt)?.artwork === cover)
    }
}
