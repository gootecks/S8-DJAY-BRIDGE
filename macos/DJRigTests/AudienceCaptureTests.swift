import AppKit
@testable import DJRig
import SwiftUI
import XCTest

/// Captures the public canvas for every scene and the private operator sheet after each real click.
/// Output is opt-in via `RIG_OPERATOR_CAPTURE_OUTPUT`. Clocks, schedules and manager rules are covered by
/// AudienceClockTests and AudienceManagerTests. The presenter here is inert: no window or display opens, and
/// every click stays inside the test panel. One test covers the actual preview in an invisible window.
/// These are test-host renders, never live or rehearsal proof.
@MainActor
final class AudienceCaptureTests: XCTestCase {
    private static let tvSize = CGSize(width: 1280, height: 720)
    private static let zone = "America/New_York"
    private static let track = PublicTrack(title: "Midnight Test Anthem", artist: "Approved Fixture Artist")

    // Centres in points from the top-left of AudienceView's fixed layout.
    private static let left: CGFloat = 122, right: CGFloat = 337
    private static let armRow: CGFloat = 297, cutRow: CGFloat = 337, stopRow: CGFloat = 377
    private static let applyRow: CGFloat = 485, shareX: CGFloat = 30, shareY: CGFloat = 260

    private func sheet(_ recorder: AudienceRecorder) -> (AudienceManager, OperatorHost) {
        let manager = AudienceManager(now: { Date(timeIntervalSince1970: 1_700_000_000) },
                                      presenter: recorder.presenter)
        return (manager, OperatorHost(AudienceView(manager: manager), size: AudienceView.size))
    }

    private func isBlack(_ image: OperatorImage) throws -> Bool {
        try isBlack(XCTUnwrap(NSBitmapImageRep(data: image.data)))
    }

    private func isBlack(_ bitmap: NSBitmapImageRep) -> Bool {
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

    // MARK: Public canvas

    func testEveryPublicSceneIsCapturedAndOnlyBlackoutIsBlack() throws {
        let output = OperatorOutput()
        let scenes: [(String, PublicScene)] = [
            ("audience-safe", .nowPlaying(nil)), ("audience-now-playing", .nowPlaying(Self.track)),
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
        let start = try XCTUnwrap(waitForCountdown(in: window), "the rehearsal must render before Blackout")
        now.addTimeInterval(1)
        manager.tick()
        let before = try XCTUnwrap(waitForCountdown(in: window, differentFrom: start),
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
        XCTAssertNotNil(try waitForCountdown(in: window, differentFrom: before),
                        "Resume must restore the advanced rehearsal countdown, not its old frame")
    }

    private func publicFrame(in window: NSWindow) throws -> NSBitmapImageRep {
        let view = try XCTUnwrap(window.contentView)
        view.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap
    }

    private func waitForCountdown(in window: NSWindow, differentFrom previous: Data? = nil) throws -> Data? {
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

    func testPublicTextIsOnlyTheApprovedFields() {
        let shown = AudienceArtCopy.lines(for: .nowPlaying(Self.track))
        XCTAssertEqual(shown, ["NOW PLAYING", Self.track.title, Self.track.artist])
        XCTAssertEqual(AudienceArtCopy.lines(for: .nowPlaying(nil)), [], "no track means generated art only")
        XCTAssertEqual(AudienceArtCopy.lines(for: .blackout), [])
        XCTAssertEqual(AudienceArtCopy.lines(for: .visual), [])
        XCTAssertEqual(AudienceArtCopy.lines(for: .countdown(10)), ["10"])
        XCTAssertEqual(AudienceArtCopy.lines(for: .celebration), ["2027", "HAPPY NEW YEAR"])
    }

    // MARK: Operator sheet, captured after each click

    func testOperatorSheetIsCapturedAfterPreviewBlackoutResumeAndStop() throws {
        let recorder = AudienceRecorder()
        let (manager, host) = sheet(recorder)
        defer { host.close(); manager.shutdown() }
        let output = OperatorOutput()
        let idle = try host.render()
        XCTAssertGreaterThanOrEqual(idle.colors, 4, "the operator sheet rendered blank")
        XCTAssertTrue(recorder.opens.isEmpty, "showing the sheet must open nothing")
        try output.save(idle, named: "audience-operator")

        try host.click(Self.left, Self.armRow) // Arm on display, none chosen
        XCTAssertFalse(manager.armed)
        XCTAssertTrue(recorder.opens.isEmpty, "no display chosen must not fall back to a window")

        try host.click(Self.right, Self.armRow) // Preview window
        XCTAssertTrue(manager.armed)
        XCTAssertEqual(recorder.opens, [UInt32?.none], "the preview is the nil display, never a real one")
        XCTAssertTrue(manager.outputLabel.hasPrefix("PREVIEW WINDOW"))
        let preview = try host.render()
        try output.save(preview, named: "audience-operator-preview")

        manager.selectMode(.visual)
        try host.click(Self.left, Self.cutRow) // Blackout
        XCTAssertTrue(manager.cutActive)
        XCTAssertEqual(recorder.scenes.last, .blackout)
        let blackout = try host.render()
        try output.save(blackout, named: "audience-operator-blackout")

        try host.click(Self.right, Self.stopRow) // Resume scene
        XCTAssertFalse(manager.cutActive)
        XCTAssertEqual(recorder.scenes.last, .visual)
        let resumed = try host.render()
        try output.save(resumed, named: "audience-operator-resume")

        try host.click(Self.left, Self.stopRow) // Close / Stop
        XCTAssertFalse(manager.armed)
        XCTAssertEqual(recorder.closes, 1)
        XCTAssertEqual(manager.scene, .blackout)
        let stopped = try host.render()
        try output.save(stopped, named: "audience-operator-stopped")

        XCTAssertEqual(Set([idle.data, preview.data, blackout.data, resumed.data, stopped.data]).count, 5,
                       "every click must change what the operator sees")
        try output.finish()
    }

    func testRehearsalButtonStartsAndCutsBackToBlack() throws {
        let recorder = AudienceRecorder()
        let (manager, host) = sheet(recorder)
        defer { host.close(); manager.shutdown() }
        try host.click(Self.right, Self.armRow)
        try host.click(Self.right, Self.applyRow)
        XCTAssertEqual(recorder.scenes.last, .countdown(2100))
        let output = OperatorOutput()
        try output.save(host.render(), named: "audience-operator-rehearsal")
        try host.click(Self.right, Self.applyRow)
        XCTAssertNil(manager.rehearsalTarget)
        XCTAssertEqual(recorder.scenes.last, .blackout)
        try output.finish()
    }

    func testTrackStaysPrivateUntilTheOperatorChecksTheBoxAndIsRevokedOnStop() throws {
        let recorder = AudienceRecorder()
        let (manager, host) = sheet(recorder)
        defer { host.close(); manager.shutdown() }
        let output = OperatorOutput()
        XCTAssertFalse(manager.shareTrack, "sharing must default to off")
        try host.click(Self.right, Self.armRow)
        manager.selectMode(.nowPlaying)
        manager.update(track: Self.track)
        XCTAssertEqual(recorder.scenes.last, .nowPlaying(nil), "an unshared track must not reach the audience")
        let before = try host.render()
        try host.click(Self.shareX, Self.shareY)
        XCTAssertTrue(manager.shareTrack)
        XCTAssertEqual(recorder.scenes.last, .nowPlaying(Self.track))
        let shared = try host.render()
        try output.save(shared, named: "audience-operator-share")
        XCTAssertNotEqual(before.data, shared.data, "the checkbox must visibly change")
        try host.click(Self.shareX, Self.shareY)
        XCTAssertFalse(manager.shareTrack)
        XCTAssertEqual(recorder.scenes.last, .nowPlaying(nil), "unchecking must withdraw the track at once")
        try host.click(Self.shareX, Self.shareY)
        try host.click(Self.left, Self.stopRow)
        XCTAssertFalse(manager.shareTrack, "stopping revokes sharing")
        try host.click(Self.right, Self.armRow)
        XCTAssertEqual(recorder.scenes.last, .nowPlaying(nil), "a new session starts unshared")
        try output.finish()
    }

    func testClosingTwiceAndSafeAreHarmless() throws {
        let recorder = AudienceRecorder()
        let (manager, host) = sheet(recorder)
        defer { host.close(); manager.shutdown() }
        try host.click(Self.right, Self.armRow)
        manager.selectMode(.visual)
        try host.click(Self.right, Self.cutRow) // Safe / Fallback
        XCTAssertEqual(manager.mode, .blackout)
        XCTAssertEqual(recorder.scenes.last, .blackout)
        try host.click(Self.left, Self.stopRow)
        try host.click(Self.left, Self.stopRow)
        XCTAssertEqual(recorder.closes, 1, "stopping twice must not close twice")
    }

    func testLockBlocksArmingButNeverStopping() throws {
        let recorder = AudienceRecorder()
        let (manager, host) = sheet(recorder)
        defer { host.close(); manager.shutdown() }
        manager.locked = true
        host.settle(until: { true })
        try host.click(Self.right, Self.armRow)
        XCTAssertFalse(manager.armed)
        XCTAssertTrue(recorder.opens.isEmpty)
        manager.locked = false
        host.settle(until: { true })
        try host.click(Self.right, Self.armRow)
        XCTAssertTrue(manager.armed)
        manager.locked = true
        host.settle(until: { true })
        try host.click(Self.left, Self.stopRow)
        XCTAssertFalse(manager.armed, "stop must work under Performance Lock")
    }

    func testBadScheduleEntryKeepsTheLastGoodScheduleAfterApplyClick() throws {
        let (manager, host) = sheet(AudienceRecorder())
        defer { host.close(); manager.shutdown() }
        manager.timeZoneText = Self.zone
        manager.latencyText = "250"
        try host.click(Self.left, Self.applyRow)
        let good = AudienceSchedule(timeZoneID: Self.zone, latencyMilliseconds: 250)
        XCTAssertEqual(manager.schedule, good)
        manager.timeZoneText = "Nope/Zone"
        try host.click(Self.left, Self.applyRow)
        XCTAssertNotNil(manager.scheduleError)
        XCTAssertEqual(manager.schedule, good)
    }

    func testLostDisplayBlanksAndDoesNotReopen() throws {
        let recorder = AudienceRecorder()
        let (manager, host) = sheet(recorder)
        defer { host.close(); manager.shutdown() }
        manager.display = 77
        host.settle(until: { true })
        try host.click(Self.left, Self.armRow)
        XCTAssertEqual(recorder.opens, [77])
        XCTAssertFalse(manager.isPreview)
        manager.outputLost()
        manager.tick()
        host.settle(limit: 0.3)
        XCTAssertFalse(manager.armed)
        XCTAssertEqual(manager.scene, .blackout)
        XCTAssertEqual(recorder.opens, [77], "a loss must never reopen by itself")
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
