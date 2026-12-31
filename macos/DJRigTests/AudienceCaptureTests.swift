import AppKit
@testable import DJRig
import SwiftUI
import XCTest

/// Captures the public canvas for every scene and the embedded operator workspace after each real click.
/// Output is opt-in via `RIG_OPERATOR_CAPTURE_OUTPUT`. Clocks, schedules and manager rules are covered by
/// AudienceClockTests and AudienceManagerTests. The presenter here is inert: no window or display opens, and
/// every click stays inside the test panel. One test covers the actual preview in an invisible window.
/// These are test-host renders, never live or rehearsal proof.
@MainActor
final class AudienceCaptureTests: XCTestCase {
    private static let tvSize = CGSize(width: 1280, height: 720)
    private static let zone = "America/New_York"
    private static let track = PublicTrack(title: "Midnight Test Anthem", artist: "Approved Fixture Artist")

    private func workspace(_ recorder: AudienceRecorder) -> (AudienceManager, OperatorHost) {
        let manager = AudienceManager(now: { Date(timeIntervalSince1970: 1_700_000_000) },
                                      presenter: recorder.presenter)
        let content = AudienceView(manager: manager).environment(\.operatorTargetMarkers, true)
        return (manager, OperatorHost(content, size: CGSize(width: 730, height: 400)))
    }

    // MARK: Public canvas

    func testEveryPublicSceneIsCapturedAndOnlyBlackoutIsBlack() throws {
        let output = OperatorOutput()
        var mix = PublicTrack(title: "On Air", artist: "First Artist", weight: 0.85, deck: 1)
        mix.companions = [PublicTrack(title: "Incoming", artist: "Second Artist", weight: 0.55, deck: 2)]
        let scenes: [(String, PublicScene)] = [
            ("audience-safe", .nowPlaying(nil)), ("audience-now-playing", .nowPlaying(Self.track)),
            ("audience-mix", .nowPlaying(mix)),
            ("audience-ten", .countdown(10)), ("audience-celebration", .celebration),
            ("audience-blackout", .blackout), ("audience-visual", .visual)
        ]
        var seen = Set<Data>()
        for (name, scene) in scenes {
            let host = OperatorHost(PublicCanvas(scene: scene), size: Self.tvSize)
            defer { host.close() }
            host.settle(limit: 0.3)
            let image = try host.render()
            seen.insert(image.data)
            try output.save(image, named: name)
            XCTAssertEqual(try isBlack(image), scene == .blackout, "\(name) black state is wrong")
        }
        XCTAssertEqual(seen.count, scenes.count, "each public state must look different")
        try output.finish()
    }

    func testPublicVisualFitsLatestExternalFrameAndRevokesStalePixels() throws {
        let clock = VisualCaptureClock()
        let mailbox = AudienceFrameMailbox(now: { clock.now })
        // A four-point stripe would be lost if the frame went through the 64 × 36 art raster.
        let size = CGSize(width: 320, height: 180)
        let canvas = PublicCanvas(scene: .visual, frames: mailbox).environment(\.displayScale, 0.2)
        let host = OperatorHost(canvas, size: size)
        defer { host.close() }
        XCTAssertEqual(host.view.bounds.size, size)
        let output = OperatorOutput()

        let wide = try visualFixture(width: 320, height: 80, color: .yellow, centerStripe: true)
        XCTAssertTrue(mailbox.offer(wide))
        try waitForVisual(in: host, output: output, named: "wide", description: "intact stripe and black bars") {
            self.matchesWideVisual($0)
        }

        let tall = try visualFixture(width: 80, height: 160, color: .cyan)
        XCTAssertTrue(mailbox.offer(tall))
        try waitForVisual(in: host, output: output, named: "tall", description: "replacement with black side bars") {
            self.matchesTallVisual($0)
        }

        clock.advance(by: AudienceArtModel.frameMaxAge + 0.1)
        try waitForVisual(
            in: host, output: output, named: "stale-fallback",
            description: "animated fallback replacing stale pixels", limit: AudienceArtModel.frameMaxAge + 0.5
        ) { bitmap in
            self.visualPixel(160, 90, in: bitmap, is: .black)
                && !self.visualPixel(120, 90, in: bitmap, is: .cyan)
                && !self.visualPixel(200, 90, in: bitmap, is: .cyan)
                && OperatorHost.colorCount(bitmap) > 4
        }
        try output.finish()
    }

    func testRehearsalPreviewFrameBlacksOutAndResumes() throws {
        _ = NSApplication.shared
        var preview: NSWindow?
        let audience = AudienceOutput { window in
            window.alphaValue = 0
            window.ignoresMouseEvents = true
            window.sharingType = .none
            window.orderBack(nil)
            preview = window
        }
        var now = Date(timeIntervalSince1970: 1_700_000_000)
        let manager = AudienceManager(now: { now }, output: audience)
        defer { manager.shutdown() }

        manager.armPreview()
        let window = try XCTUnwrap(preview)
        manager.toggleRehearsal()
        let start = try XCTUnwrap(waitForPublicFrame(in: window), "the rehearsal must render before Blackout")
        now.addTimeInterval(1)
        manager.tick()
        let before = try XCTUnwrap(waitForPublicFrame(in: window, differentFrom: start),
                                   "the armed public frame must follow a countdown tick")

        manager.cutToBlack()
        XCTAssertTrue(manager.cutActive)
        XCTAssertTrue(try isBlack(publicFrame(in: window)), "Blackout must blank the public frame immediately")
        now.addTimeInterval(2)
        manager.tick()
        RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
        CATransaction.flush()
        XCTAssertTrue(try isBlack(publicFrame(in: window)), "the rehearsal must stay black after ticking")

        manager.resume()
        XCTAssertNotNil(try waitForPublicFrame(in: window, differentFrom: before),
                        "Resume must restore the advanced rehearsal countdown, not its old frame")
    }

    func testPublicTextIsOnlyTheApprovedFields() {
        let shown = AudienceArtCopy.lines(for: .nowPlaying(Self.track))
        XCTAssertEqual(shown, ["NOW PLAYING", Self.track.title, Self.track.artist])
        XCTAssertEqual(AudienceArtCopy.lines(for: .nowPlaying(nil)), [], "no track means generated art only")
        XCTAssertEqual(AudienceArtCopy.lines(for: .blackout), [])
        XCTAssertEqual(AudienceArtCopy.lines(for: .visual), [])
        XCTAssertEqual(AudienceArtCopy.lines(for: .countdown(10)), ["10"])
        XCTAssertEqual(AudienceArtCopy.lines(for: .celebration), ["2027", "HAPPY NEW YEAR"])
    }

    // MARK: Operator workspace, captured after each click

    func testOperatorWorkspaceIsCapturedAfterPreviewBlackoutResumeAndStop() throws {
        let recorder = AudienceRecorder()
        let (manager, host) = workspace(recorder)
        defer { host.close(); manager.shutdown() }
        let output = OperatorOutput()
        let idle = try host.render()
        XCTAssertGreaterThanOrEqual(idle.colors, 4, "the operator workspace rendered blank")
        XCTAssertTrue(recorder.opens.isEmpty, "showing the workspace must open nothing")
        try output.save(idle, named: "audience-operator")

        try host.revealAudience("armDisplay")
        try host.clickAudience("armDisplay")
        XCTAssertFalse(manager.armed)
        XCTAssertTrue(recorder.opens.isEmpty, "no display chosen must not fall back to a window")

        try host.clickAudience("preview")
        XCTAssertTrue(manager.armed)
        XCTAssertEqual(recorder.opens, [UInt32?.none], "the preview is the nil display, never a real one")
        XCTAssertTrue(manager.outputLabel.hasPrefix("PREVIEW WINDOW"))
        let preview = try host.render()
        try output.save(preview, named: "audience-operator-preview")

        manager.selectMode(.visual)
        try host.clickAudience("blackout")
        XCTAssertTrue(manager.cutActive)
        XCTAssertEqual(recorder.scenes.last, .blackout)
        let blackout = try host.render()
        try output.save(blackout, named: "audience-operator-blackout")

        try host.clickAudience("resume")
        XCTAssertFalse(manager.cutActive)
        XCTAssertEqual(recorder.scenes.last, .visual)
        let resumed = try host.render()
        try output.save(resumed, named: "audience-operator-resume")

        try host.clickAudience("stop")
        XCTAssertFalse(manager.armed)
        XCTAssertEqual(recorder.closes, 1)
        XCTAssertEqual(manager.scene, .blackout)
        let stopped = try host.render()
        try output.save(stopped, named: "audience-operator-stopped")

        XCTAssertEqual(Set([idle.data, preview.data, blackout.data, resumed.data, stopped.data]).count, 5,
                       "every click must change what the operator sees")
        try output.finish()
    }

    func testRehearsalIsReachableAndSafetyControlsStayPinnedWhileScrolling() throws {
        let recorder = AudienceRecorder()
        let (manager, host) = workspace(recorder)
        defer { host.close(); manager.shutdown() }
        try host.revealAudience("preview")
        try host.clickAudience("preview")
        let safety = ["blackout", "safe", "resume", "stop"]
        let before = try safety.map { try XCTUnwrap(host.targetPoint("audience.\($0)")) }
        try host.revealAudience("schedule")
        try host.clickAudience("schedule")
        let scrolled = try host.revealAudience("apply")
        XCTAssertTrue(scrolled, "the expanded editor must be reachable below the fold")
        XCTAssertEqual(try safety.map { try XCTUnwrap(host.targetPoint("audience.\($0)")) }, before)
        try host.revealAudience("rehearsal")
        try host.clickAudience("rehearsal")
        XCTAssertEqual(recorder.scenes.last, .countdown(2100))
        let output = OperatorOutput()
        try output.save(host.render(), named: "audience-operator-rehearsal")
        try host.clickAudience("blackout")
        XCTAssertEqual(recorder.scenes.last, .blackout)
        try host.clickAudience("resume")
        XCTAssertEqual(recorder.scenes.last, .countdown(2100))
        try host.revealAudience("rehearsal")
        try host.clickAudience("rehearsal")
        XCTAssertNil(manager.rehearsalTarget)
        XCTAssertEqual(recorder.scenes.last, .blackout)
        try host.clickAudience("stop")
        XCTAssertFalse(manager.armed)
        try output.finish()
    }

    func testTrackStaysPrivateUntilTheOperatorChecksTheBoxAndIsRevokedOnStop() throws {
        let recorder = AudienceRecorder()
        let (manager, host) = workspace(recorder)
        defer { host.close(); manager.shutdown() }
        let output = OperatorOutput()
        XCTAssertFalse(manager.shareTrack, "sharing must default to off")
        try host.revealAudience("preview")
        try host.clickAudience("preview")
        manager.selectMode(.nowPlaying)
        manager.update(.text(Self.track))
        XCTAssertEqual(recorder.scenes.last, .nowPlaying(nil), "an unshared track must not reach the audience")
        try host.revealAudience("shareTrack")
        let before = try host.render()
        try host.clickAudience("shareTrack")
        XCTAssertTrue(manager.shareTrack)
        XCTAssertEqual(recorder.scenes.last, .nowPlaying(Self.track))
        let shared = try host.render()
        try output.save(shared, named: "audience-operator-share")
        XCTAssertNotEqual(before.data, shared.data, "the checkbox must visibly change")
        try host.clickAudience("shareTrack")
        XCTAssertFalse(manager.shareTrack)
        XCTAssertEqual(recorder.scenes.last, .nowPlaying(nil), "unchecking must withdraw the track at once")
        try host.clickAudience("shareTrack")
        try host.clickAudience("stop")
        XCTAssertFalse(manager.shareTrack, "stopping revokes sharing")
        try host.revealAudience("preview")
        try host.clickAudience("preview")
        XCTAssertEqual(recorder.scenes.last, .nowPlaying(nil), "a new session starts unshared")
        try output.finish()
    }

    func testClosingTwiceAndSafeAreHarmless() throws {
        let recorder = AudienceRecorder()
        let (manager, host) = workspace(recorder)
        defer { host.close(); manager.shutdown() }
        try host.revealAudience("preview")
        try host.clickAudience("preview")
        manager.selectMode(.visual)
        try host.clickAudience("safe")
        XCTAssertEqual(manager.mode, .blackout)
        XCTAssertEqual(recorder.scenes.last, .blackout)
        try host.clickAudience("stop")
        try host.clickAudience("stop")
        XCTAssertEqual(recorder.closes, 1, "stopping twice must not close twice")
    }

    func testLockBlocksArmingButNeverStopping() throws {
        let recorder = AudienceRecorder()
        let (manager, host) = workspace(recorder)
        defer { host.close(); manager.shutdown() }
        manager.locked = true
        try host.revealAudience("preview")
        try host.clickAudience("preview")
        XCTAssertFalse(manager.armed)
        XCTAssertTrue(recorder.opens.isEmpty)
        manager.locked = false
        try host.revealAudience("preview")
        try host.clickAudience("preview")
        XCTAssertTrue(manager.armed)
        manager.locked = true
        try host.clickAudience("stop")
        XCTAssertFalse(manager.armed, "stop must work under Performance Lock")
    }

    func testPendingScheduleIsVisibleWhenCollapsedAndBadApplyKeepsTheLastGoodSchedule() throws {
        let (manager, host) = workspace(AudienceRecorder())
        defer { host.close(); manager.shutdown() }
        try host.revealAudience("schedule")
        try host.clickAudience("schedule")
        try host.revealAudience("timeZone")
        try host.revealAudience("latency")
        manager.timeZoneText = Self.zone
        manager.latencyText = "250"
        try host.revealAudience("schedule")
        try host.clickAudience("schedule")
        XCTAssertNil(host.targetView("audience.apply"), "the editor should be collapsed")
        try host.revealAudience("schedulePending")
        try host.revealAudience("schedule")
        try host.clickAudience("schedule")
        try host.revealAudience("apply")
        try OperatorOutput().save(host.render(), named: "audience-schedule")
        try host.clickAudience("apply")
        let good = AudienceSchedule(timeZoneID: Self.zone, latencyMilliseconds: 250)
        XCTAssertEqual(manager.schedule, good)
        XCTAssertNil(host.targetView("audience.schedulePending"), "applying clears the pending indicator")
        manager.timeZoneText = "Nope/Zone"
        try host.revealAudience("apply")
        try host.clickAudience("apply")
        XCTAssertNotNil(manager.scheduleError)
        XCTAssertEqual(manager.schedule, good)
    }
}

extension AudienceCaptureTests {
    private final class VisualCaptureClock {
        private let lock = NSLock()
        private var date = Date(timeIntervalSince1970: 1_700_000_000)

        var now: Date {
            lock.withLock { date }
        }

        func advance(by interval: TimeInterval) {
            lock.withLock { date.addTimeInterval(interval) }
        }
    }

    private func visualFixture(width: Int, height: Int, color: NSColor, centerStripe: Bool = false) throws -> CGImage {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        try context.setFillColor(XCTUnwrap(color.usingColorSpace(.sRGB)).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        if centerStripe {
            try context.setFillColor(XCTUnwrap(NSColor.magenta.usingColorSpace(.sRGB)).cgColor)
            context.fill(CGRect(x: width / 2 - 2, y: 0, width: 4, height: height))
        }
        return try XCTUnwrap(context.makeImage())
    }

    private func matchesWideVisual(_ bitmap: NSBitmapImageRep) -> Bool {
        visualPixel(4, 90, in: bitmap, is: .yellow)
            && visualPixel(316, 90, in: bitmap, is: .yellow)
            && visualPixel(80, 46, in: bitmap, is: .black)
            && visualPixel(80, 54, in: bitmap, is: .yellow)
            && visualPixel(80, 126, in: bitmap, is: .yellow)
            && visualPixel(80, 134, in: bitmap, is: .black)
            && visualPixel(154, 90, in: bitmap, is: .yellow)
            && visualPixel(160, 90, in: bitmap, is: .magenta)
            && visualPixel(166, 90, in: bitmap, is: .yellow)
    }

    private func matchesTallVisual(_ bitmap: NSBitmapImageRep) -> Bool {
        visualPixel(112, 90, in: bitmap, is: .black)
            && visualPixel(120, 90, in: bitmap, is: .cyan)
            && visualPixel(160, 4, in: bitmap, is: .cyan)
            && visualPixel(160, 176, in: bitmap, is: .cyan)
            && visualPixel(200, 90, in: bitmap, is: .cyan)
            && visualPixel(208, 90, in: bitmap, is: .black)
    }

    private func visualColor(_ col: Int, _ row: Int, in bitmap: NSBitmapImageRep) -> NSColor? {
        // The host is 320 × 180 points; the cached bitmap can be at a different backing scale.
        bitmap.colorAt(x: col * bitmap.pixelsWide / 320, y: row * bitmap.pixelsHigh / 180)?.usingColorSpace(.sRGB)
    }

    private func visualPixel(_ col: Int, _ row: Int, in bitmap: NSBitmapImageRep, is expected: NSColor) -> Bool {
        guard let actual = visualColor(col, row, in: bitmap), actual.alphaComponent > 0.99,
              let expected = expected.usingColorSpace(.sRGB) else { return false }
        // AppKit caches through the host display profile. Match the fixture hues, not device RGB.
        if expected.brightnessComponent == 0 {
            return actual.brightnessComponent < 0.08
        }
        return actual.brightnessComponent > 0.8 && actual.saturationComponent > 0.6
            && abs(actual.hueComponent - expected.hueComponent) < 0.04
    }

    private func waitForVisual(
        in host: OperatorHost, output: OperatorOutput, named name: String, description: String,
        limit: TimeInterval = 0.5, matching matches: (NSBitmapImageRep) -> Bool
    ) throws {
        var lastBitmap: NSBitmapImageRep?
        let matched = host.settle(limit: limit) {
            guard let bitmap = try? publicFrame(in: host.window) else { return false }
            lastBitmap = bitmap
            return matches(bitmap)
        }
        let filename = "audience-visual-external-\(name)"
        let bitmap = try XCTUnwrap(lastBitmap, "No bitmap for \(description); host bounds \(host.view.bounds)")
        if !matched {
            try? saveVisual(bitmap, to: output, named: "\(filename)-timeout")
        }
        let capture = try XCTUnwrap(matched ? bitmap : nil, """
        Public Canvas did not show \(description); \(bitmap.pixelsWide) × \(bitmap.pixelsHigh) bitmap,
        center \(visualColor(160, 90, in: bitmap)?.description ?? "unavailable")
        """)
        try saveVisual(capture, to: output, named: filename)
    }

    private func saveVisual(_ bitmap: NSBitmapImageRep, to output: OperatorOutput, named name: String) throws {
        guard output.directory != nil else { return }
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try output.save(OperatorImage(data: data, colors: OperatorHost.colorCount(bitmap)), named: name)
    }

    func isBlack(_ image: OperatorImage) throws -> Bool {
        try isBlack(XCTUnwrap(NSBitmapImageRep(data: image.data)))
    }

    func isBlack(_ bitmap: NSBitmapImageRep) -> Bool {
        let stepX = max(bitmap.pixelsWide / 64, 1), stepY = max(bitmap.pixelsHigh / 36, 1)
        for row in stride(from: 0, to: bitmap.pixelsHigh, by: stepY) {
            for col in stride(from: 0, to: bitmap.pixelsWide, by: stepX) {
                guard let color = bitmap.colorAt(x: col, y: row)?.usingColorSpace(.deviceRGB) else { return false }
                let light = color.redComponent + color.greenComponent + color.blueComponent
                if light > 0.03 || color.alphaComponent < 0.99 {
                    return false
                }
            }
        }
        return true
    }

    func publicFrame(in window: NSWindow) throws -> NSBitmapImageRep {
        let view = try XCTUnwrap(window.contentView)
        view.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap
    }

    func waitForPublicFrame(in window: NSWindow, differentFrom previous: Data? = nil) throws -> Data? {
        let deadline = Date().addingTimeInterval(0.5)
        repeat {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
            CATransaction.flush()
            let frame = try publicFrame(in: window)
            guard !isBlack(frame), OperatorHost.colorCount(frame) > 2 else { continue }
            if let data = frame.representation(using: .png, properties: [:]), data != previous {
                return data
            }
        } while Date() < deadline
        return nil
    }
}

@MainActor
extension OperatorHost {
    func clickAudience(_ name: String) throws {
        try clickTarget("audience.\(name)")
    }

    @discardableResult
    func revealAudience(_ name: String) throws -> Bool {
        settle(until: { true })
        func scrollView(in branch: NSView) -> NSScrollView? {
            branch as? NSScrollView ?? branch.subviews.lazy.compactMap { scrollView(in: $0) }.first
        }
        let scroll = try XCTUnwrap(scrollView(in: view), "Audience must have a scrolling content viewport")
        let clip = scroll.contentView
        let document = try XCTUnwrap(scroll.documentView)
        // Visit overlapping viewport-sized steps from the top. Stop as soon as the
        // named target is inside the clip view rather than guessing an offset.
        let height = clip.bounds.height
        let strideHeight = max(1, height / 2)
        let distance = max(0, document.frame.height - height)
        for step in 0 ... Int(ceil(distance / strideHeight)) {
            let offset = min(distance, CGFloat(step) * strideHeight)
            clip.scroll(to: CGPoint(x: clip.bounds.minX, y: document.isFlipped ? offset : distance - offset))
            scroll.reflectScrolledClipView(clip)
            settle(until: { true })
            if targetPoint("audience.\(name)", inside: clip) != nil {
                return step > 0
            }
        }
        XCTFail("audience.\(name) never scrolled into the viewport")
        throw OperatorCaptureError.invalidClick
    }
}

extension AudienceFeed.Selection {
    static func text(_ track: PublicTrack) -> Self {
        Self(layers: [AudienceFeed.Layer(track: track, recording: nil, expiresAt: .infinity)], checkedAt: 0)
    }
}

/// Records what the presenter was asked to do. No window, display or file is ever involved.
final class AudienceRecorder {
    var opens: [UInt32?] = []
    var scenes: [PublicScene] = []
    var closes = 0

    var presenter: AudiencePresenter {
        AudiencePresenter(
            open: { [self] display in
                opens.append(display)
                return true
            },
            present: { [self] scene in scenes.append(scene) },
            close: { [self] in closes += 1 },
            failure: { "inert" }
        )
    }
}
