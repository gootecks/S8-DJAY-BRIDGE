import AppKit
import Combine
@testable import DJRig
import QuartzCore
import XCTest

/// Real Mac Preview and shared model polling, driven by decoded fixtures, not an OSC or WebSocket connection.
@MainActor
final class AudienceRelaunchPreviewTests: XCTestCase {
    func testPausedReceiverReplacementKeepsPreviewAndRecoversEachDeck() async throws {
        try await exerciseReplacement(playing: false, losePreview: false)
    }

    func testPlayingReceiverReplacementKeepsPreviewAndBlocksRefresh() async throws {
        try await exerciseReplacement(playing: true, losePreview: false)
    }

    func testPausedReceiverReplacementAfterPreviewLossRequiresNewConsent() async throws {
        try await exerciseReplacement(playing: false, losePreview: true)
    }

    func testPlayingReceiverReplacementAfterPreviewLossRequiresNewConsent() async throws {
        try await exerciseReplacement(playing: true, losePreview: true)
    }

    private func exerciseReplacement(playing: Bool, losePreview: Bool) async throws {
        let artifacts = try localArtifacts()
        let rig = try RelaunchPreviewRig(artifacts: artifacts, playing: playing, losePreview: losePreview)
        addTeardownBlock { await rig.tearDown() }
        let monitorWaiting = expectation(description: "isolated receiver is being supervised")
        rig.runtime.onPause = { [weak runtime = rig.runtime] in
            runtime?.onPause = nil
            monitorWaiting.fulfill()
        }
        let ready = expectation(description: "shared rig model is ready")
        let observation = rig.model.$phase.first(where: { $0 == .ready }).sink { _ in ready.fulfill() }
        rig.model.launch()
        await fulfillment(of: [ready, monitorWaiting], timeout: 2)
        observation.cancel()

        let before = try rig.seedOriginal()
        XCTAssertEqual(rig.model.controls.confirmedPlaying?(1), playing)
        XCTAssertEqual(rig.model.controls.confirmedPlaying?(2), playing)
        XCTAssertEqual(rig.model.canRefreshTitles, !playing)
        if playing {
            XCTAssertTrue(rig.model.manualTitleRefreshRefusal?.contains("playback was detected") == true)
        }
        let oldProof = try ProofPeers(deck: 3, readout: XCTUnwrap(rig.model.workspace.browseReadout))
        XCTAssertNil(oldProof.refusal())
        let originalWindow = rig.preview.window
        XCTAssertTrue(rig.manager.armed)
        XCTAssertTrue(rig.preview.output.isPreview)
        try await exerciseLayers(rig)

        if losePreview {
            originalWindow.close() // Exercise the same loss callback used when the Preview is closed externally.
            XCTAssertFalse(rig.manager.armed)
            XCTAssertFalse(rig.manager.shareTrack)
        }
        try await replaceReceiver(rig, previousWindow: originalWindow)
        XCTAssertEqual(oldProof.refusal(), .deckStale)
        try recoverDecks(rig, previousLoad: before)
        XCTAssertEqual(oldProof.refusal(), .deckStale)
        try await rearmWithoutConsent(rig, previousWindow: originalWindow)
    }

    private func localArtifacts() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment["RIG_LOCAL_PREVIEW"], !path.isEmpty else {
            throw XCTSkip("Set RIG_LOCAL_PREVIEW to a private output directory for the real Mac Preview check.")
        }
        _ = NSApplication.shared
        let url = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func exerciseLayers(_ rig: RelaunchPreviewRig) async throws {
        XCTAssertTrue(rig.preview.window.isVisible)
        XCTAssertTrue(rig.preview.output.isPreview)
        rig.manager.setLayer(.visual, enabled: true)
        let initial = try rig.backdropHost()
        try await captureLocalMotion(rig, stage: "before")

        rig.manager.setShareTrack(true)
        rig.manager.setLayer(.nowPlaying, enabled: true)
        rig.poll()
        XCTAssertTrue(try rig.backdropHost() === initial)
        XCTAssertEqual(rig.manager.visibleLayers, rig.playing ? [.visual, .nowPlaying] : .visual)
        XCTAssertEqual(rig.manager.scene.publicTrack?.title, rig.playing ? "Old Left" : nil)
        if rig.playing {
            try await captureSharedTitle(rig, stage: "original-shared-title")
            rig.manager.setLayer(.visual, enabled: true)
        }

        let beforeCut = try rig.backdropHost()
        rig.manager.cutToBlack()
        try rig.preview.captureBlack(to: rig.artifacts, named: "\(rig.prefix)-cut")
        XCTAssertNil(beforeCut.superview)
        rig.manager.resume()
        XCTAssertFalse(try rig.backdropHost() === beforeCut)
    }

    private func replaceReceiver(_ rig: RelaunchPreviewRig, previousWindow: NSWindow) async throws {
        let backdrop = rig.losePreview ? nil : try rig.backdropHost()
        let child = try XCTUnwrap(rig.runtime.children.first)
        child.isRunning = false
        rig.poll() // Detect owned receiver exit and replace the subscription before sampling again.
        XCTAssertEqual(rig.feed.starts, 2)
        XCTAssertEqual(rig.feed.stops, 1)
        XCTAssertNil(rig.model.panels.readout.source)
        XCTAssertNil(rig.model.panels.livePair.left.title)
        XCTAssertNil(rig.model.panels.livePair.right.title)
        XCTAssertNil(rig.model.controls.confirmedPlaying?(1))
        XCTAssertNil(rig.model.panels.readout.resolvedLoad(for: 1))
        XCTAssertNil(rig.model.panels.readout.resolvedLoad(for: 2))
        XCTAssertNil(rig.manager.scene.publicTrack)
        XCTAssertNil(rig.model.titleRefresh)
        if rig.losePreview {
            XCTAssertFalse(previousWindow.isVisible)
            XCTAssertFalse(rig.preview.output.active)
        } else {
            XCTAssertTrue(previousWindow.isVisible)
            XCTAssertTrue(rig.manager.armed)
            XCTAssertTrue(try rig.backdropHost() === backdrop)
            XCTAssertEqual(rig.manager.visibleLayers, .visual)
            try await captureLocalMotion(rig, stage: "receiver-replaced")
        }
    }

    private func recoverDecks(_ rig: RelaunchPreviewRig, previousLoad: RigReadout.ResolvedLoad) throws {
        rig.decoded = RigFeedState(phase: .open, requestedAt: 6000, openedAt: 6000)
        try rig.receive(rigSource(1, at: 6000, session: otherRigSession), at: 6000)
        let oldFrame = rig.frame(2, deck: 1, title: "Old Left", at: 6001, session: rigSession, playing: rig.playing)
        XCTAssertFalse(try rig.accept(oldFrame, at: 6001)) // Timely but from the retired source.
        try rig.receive(rig.frame(2, deck: 1, title: "New Left", at: 6002, playing: rig.playing), at: 6002)
        rig.publish(at: 6002)
        XCTAssertEqual(rig.model.panels.livePair.left.title, "New Left")
        XCTAssertNil(rig.model.panels.livePair.right.title)
        XCTAssertNotEqual(rig.model.panels.readout.resolvedLoad(for: 1), previousLoad)

        try rig.receive(rig.frame(3, deck: 2, title: "New Right", at: 7003, playing: rig.playing), at: 7003)
        rig.publish(at: 7003) // A has aged out; B cannot validate A or renew its title/load proof.
        XCTAssertNil(rig.model.panels.livePair.left.title)
        XCTAssertEqual(rig.model.panels.livePair.right.title, "New Right")
        XCTAssertNil(rig.model.panels.readout.resolvedLoad(for: 1))
        XCTAssertNotNil(rig.model.panels.readout.resolvedLoad(for: 2))
        XCTAssertEqual(rig.model.controls.confirmedPlaying?(2), rig.playing)
        XCTAssertNil(rig.model.controls.confirmedPlaying?(1))

        try rig.receive(rig.frame(4, deck: 1, title: "New Left", at: 7004, playing: rig.playing), at: 7004)
        rig.publish(at: 7004)
        XCTAssertEqual(rig.model.panels.livePair.left.title, "New Left")
        XCTAssertEqual(rig.model.panels.livePair.right.title, "New Right")
        XCTAssertEqual(rig.model.panels.readout.resolvedLoad(for: 1)?.session, otherRigSession)
        XCTAssertEqual(rig.model.panels.readout.resolvedLoad(for: 2)?.session, otherRigSession)
        XCTAssertEqual(rig.model.controls.confirmedPlaying?(1), rig.playing)
        if rig.playing {
            XCTAssertFalse(rig.model.canRefreshTitles)
            XCTAssertTrue(rig.model.manualTitleRefreshRefusal?.contains("playback was detected") == true)
            XCTAssertNil(rig.model.titleRefresh)
        }
    }

    private func rearmWithoutConsent(_ rig: RelaunchPreviewRig, previousWindow: NSWindow) async throws {
        if !rig.losePreview {
            rig.manager.disarm()
            XCTAssertFalse(previousWindow.isVisible)
        }
        rig.manager.armPreview()
        XCTAssertFalse(rig.preview.window === previousWindow)
        XCTAssertTrue(rig.preview.window.isVisible)
        XCTAssertTrue(rig.preview.output.isPreview)
        XCTAssertFalse(rig.manager.shareTrack)
        try rig.preview.captureBlack(to: rig.artifacts, named: "\(rig.prefix)-reopened")

        rig.manager.setLayer(.nowPlaying, enabled: true)
        // Publish fresh on-air B even on the initially paused path; a black frame cannot be explained by no feed.
        try rig.receive(rig.frame(5, deck: 2, title: "New Right", at: 7005, playing: true), at: 7005)
        rig.publish(at: 7005)
        XCTAssertEqual(rig.model.controls.confirmedPlaying?(2), true)
        XCTAssertEqual(rig.model.panels.livePair.right.title, "New Right")
        XCTAssertFalse(rig.manager.shareTrack)
        XCTAssertNil(rig.manager.scene.publicTrack)
        try rig.preview.captureBlack(to: rig.artifacts, named: "\(rig.prefix)-unshared")

        rig.manager.setLayer(.visual, enabled: true)
        XCTAssertEqual(rig.manager.layers, [.visual, .nowPlaying])
        try await captureLocalMotion(rig, stage: "reopened-visual-only")
        rig.manager.setLayer(.visual, enabled: false)
        try rig.preview.captureBlack(to: rig.artifacts, named: "\(rig.prefix)-visual-removed-still-unshared")

        rig.manager.setShareTrack(true)
        rig.poll()
        let titles = rig.manager.scene.publicTrack?.visibleLayers.map(\.title) ?? []
        XCTAssertTrue(titles.contains("New Right"))
        try await captureSharedTitle(rig, stage: "reopened-shared-title")
        rig.manager.disarm()
    }

    private func captureLocalMotion(_ rig: RelaunchPreviewRig, stage: String) async throws {
        var first: PreviewPixels?
        try await captureBacking(rig, stage: stage, expecting: "moving generated color rings") { pixels in
            let rings = (0 ..< pixels.pixelCount).filter { pixel in
                let color = pixels.rgb(at: pixel)
                return color.max() - color.min() >= 32
            }
            // Colored local rings and movement at their coordinates are independent of any white title.
            guard rings.count >= 24 else { return false }
            guard let previous = first else {
                first = pixels
                return false
            }
            return rings.count(where: { pixels.delta(to: previous, at: $0) >= 48 }) >= 12
        }
    }

    private func captureSharedTitle(_ rig: RelaunchPreviewRig, stage: String) async throws {
        // Bright lettering is distinct from the black card fill and its low-opacity white border.
        rig.manager.setLayer(.visual, enabled: false)
        rig.poll()
        try await captureBacking(rig, stage: stage, expecting: "bright fixture lettering") { pixels in
            let white = (0 ..< pixels.pixelCount).count { pixels.rgb(at: $0).min() >= 140 }
            if white < 12 {
                rig.poll()
                return false
            }
            return true
        }
    }

    private func captureBacking(
        _ rig: RelaunchPreviewRig, stage: String, expecting evidence: String, accepts: (PreviewPixels) -> Bool
    ) async throws {
        // Suspend the XCTest task between attempts so AppKit and main-actor render completions can run.
        let (ticks, signal) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { _ in signal.yield(()) }
        RunLoop.main.add(timer, forMode: .common)
        defer {
            timer.invalidate()
            signal.finish()
        }
        let deadline = ProcessInfo.processInfo.systemUptime + 2
        let first = try rig.preview.capture()
        var matched: NSBitmapImageRep?
        for await _ in ticks {
            try Task.checkCancellation()
            let (bitmap, pixels) = try capturePixels(rig.preview)
            if accepts(pixels) {
                matched = bitmap
                break
            }
            guard ProcessInfo.processInfo.systemUptime < deadline else { break }
        }
        let name = "\(rig.prefix)-\(stage)"
        if matched == nil {
            try rig.preview.save(first, to: rig.artifacts, named: "\(name)-first-failed-backing")
        }
        let bitmap = try XCTUnwrap(matched, "\(stage): expected \(evidence) in the actual Preview backing.")
        try rig.preview.save(bitmap, to: rig.artifacts, named: name)
    }

    private func capturePixels(_ preview: AudienceLocalPreview) throws -> (NSBitmapImageRep, PreviewPixels) {
        CATransaction.flush()
        let bitmap = try preview.capture()
        let image = try XCTUnwrap(bitmap.cgImage)
        return try (bitmap, PreviewPixels.read(image, width: 96, height: 54, fittingIn: nil))
    }
}

@MainActor
private final class RelaunchPreviewRig {
    let preview: AudienceLocalPreview
    let model: RigModel
    let runtime = ServiceRuntime()
    let feed = FakeRigFeed()
    let artifacts: URL
    let playing: Bool
    let losePreview: Bool
    private let hardware: HardwareFixture
    private let suite = "AudienceRelaunchPreviewTests-\(UUID().uuidString)"
    private let defaults: UserDefaults
    private let decoder = HubFrame.makeDecoder()
    private let routes: [Int: AudienceRoute] = [1: .through, 2: .through]
    var decoded = RigFeedState(phase: .open)

    var manager: AudienceManager {
        model.audience
    }

    var prefix: String {
        "relaunch-\(playing ? "playing" : "paused")-\(losePreview ? "loss" : "plain")"
    }

    init(artifacts: URL, playing: Bool, losePreview: Bool) throws {
        hardware = try HardwareFixture()
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        preview = try AudienceLocalPreview(playback: AudiencePlayback { _ in nil })
        self.artifacts = artifacts
        self.playing = playing
        self.losePreview = losePreview
        model = RigModel(
            defaults: defaults, shows: RigShows(store: ShowArchiveStore(directory: hardware.directory)),
            preflight: RigPreflightMonitor(backend: InertMIDIBackend(), store: nil),
            hardware: hardware.makeHardware(), service: RigService(runtime: runtime), session: RigSession(feed: feed),
            audience: preview.manager
        )
        feed.resetOnStop = true
        manager.setArtwork(false)
        manager.setArtist(false)
        model.select(1, on: .left)
        model.select(2, on: .right)
    }

    func tearDown() async {
        await model.shutdown()
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: hardware.directory)
    }

    func seedOriginal() throws -> RigReadout.ResolvedLoad {
        try receive(rigSource(1, at: 5000), at: 5000)
        try receive(frame(2, deck: 1, title: "Old Left", at: 5001, session: rigSession, playing: playing), at: 5001)
        try receive(frame(3, deck: 2, title: "Old Right", at: 5001, session: rigSession, playing: playing), at: 5001)
        try receive(rigDeck(4, at: 5001, deck: 3, with: [
            "state": "unloaded", "loaded": false, "playing": false
        ]), at: 5001)
        var untitled = frame(5, deck: 4, title: "", at: 5001, session: rigSession, playing: false)
        untitled["title"] = NSNull()
        try receive(untitled, at: 5001)
        publish(at: 5001)
        XCTAssertEqual(model.panels.livePair.left.title, "Old Left")
        XCTAssertEqual(model.panels.livePair.right.title, "Old Right")
        XCTAssertTrue(model.panels.readout.needsSenderRefresh, "Untitled D exercises the actual sender refresh guard.")
        return try XCTUnwrap(model.panels.readout.resolvedLoad(for: 1))
    }

    func frame(
        _ sequence: UInt64, deck: Int, title: String, at time: Double,
        session: String = otherRigSession, playing: Bool
    ) -> [String: Any] {
        rigDeck(sequence, at: time, deck: deck, with: [
            "session_id": session, "title": title, "state": playing ? "playing" : "paused", "playing": playing,
            "identity": "resolved", "track_id": "fixture-\(deck)",
            "coach": ["schema": "coach/1", "line_fader": 1, "audible": true]
        ])
    }

    func accept(_ fields: [String: Any], at now: Double) throws -> Bool {
        let bytes = try JSONSerialization.data(withJSONObject: fields)
        return try decoded.receive(decoder.decode(HubFrame.self, from: bytes), at: now)
    }

    func receive(_ fields: [String: Any], at now: Double) throws {
        XCTAssertTrue(try accept(fields, at: now), "Expected the real deck-state decoder to accept the fixture.")
    }

    func publish(at now: Double) {
        feed.readout = decoded.snapshot(at: now)
        poll()
    }

    func poll() {
        model.poll(routes: routes)
    }

    func backdropHost() throws -> NSView {
        try XCTUnwrap(preview.window.contentView?.subviews.first, "Expected the local visual backdrop host.")
    }
}
