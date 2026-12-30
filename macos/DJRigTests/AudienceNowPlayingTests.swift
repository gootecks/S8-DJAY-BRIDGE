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

    private func selection(onAir: Int, second: String = "Solstice") throws -> AudienceFeed.Selection {
        var feed = RigFeedState(phase: .open)
        func receive(_ record: [String: Any]) throws {
            let data = try JSONSerialization.data(withJSONObject: record)
            try feed.receive(HubFrame.makeDecoder().decode(HubFrame.self, from: data), at: 5000)
        }
        try receive(rigSource(1, at: 5000))
        for deck in 1 ... 4 {
            let title = deck == 1 ? "Lagoon" : second
            let coach: [String: Any] = [
                "schema": "coach/1", "audible": deck == onAir, "line_fader": deck == onAir ? 1 : 0, "vocals": 1
            ]
            let fields: [String: Any] = deck <= 2 ? [
                "title": title, "artist": deck == 1 ? "Tide" : "Arc", "playing_source": "inferred",
                "identity": "resolved", "track_id": title, "coach": coach
            ] : ["state": "unloaded", "loaded": false, "playing": false]
            try receive(rigDeck(UInt64(deck + 1), at: 5000, deck: deck, with: fields))
        }
        let now = ProcessInfo.processInfo.systemUptime
        return try XCTUnwrap(AudienceFeed.selection(readout: feed.snapshot(at: 5000), sampledAt: now, now: now))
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

    func testNowPlayingPreviewSwitchesArtAndWithdrawsText() async throws {
        _ = NSApplication.shared
        var preview: NSWindow?
        let output = AudienceOutput(orderWindow: { window in
            window.alphaValue = 0
            window.ignoresMouseEvents = true
            window.sharingType = .none
            window.orderBack(nil)
            preview = window
        })
        let playback = fixturePlayback()
        let manager = AudienceManager(output: output, playback: playback)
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

    func testMissingCoverDoesNotSuppressTextAndStaleEvidenceRevokesBoth() async throws {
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
        try manager.update(selection(onAir: 2, second: "Night"))
        await playback.pending?.value
        manager.tick()
        XCTAssertEqual(manager.scene, .nowPlaying(PublicTrack(title: "Night", artist: "Arc")))
        manager.update(nil)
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
