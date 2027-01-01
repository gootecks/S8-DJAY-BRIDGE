import AppKit
@testable import DJRig
import QuartzCore
import Vision
import XCTest

/// Opt-in AppKit backing evidence with a trusted live visual and an app-off synthetic mix.
@MainActor
final class AudienceLayerPreviewTests: XCTestCase {
    private let covers: [CompositionPreviewCover] = [.coral, .lime]
    private let all: AudienceLayers = [.visual, .countdown, .nowPlaying]
    private let countdownBand = CGRect(x: 0, y: 0.5, width: 1, height: 0.5)

    func testAllLayersShareThePreviewAndCutNeverReplaysCelebration() throws {
        let (source, artifacts) = try AudienceLocalPreview.trustedEnvironment()
        let timeline = try LayerPreviewTimeline()
        let mix = try CompositionPreviewMix()
        let preview = try AudienceLocalPreview(
            playback: mix.playback, now: { timeline.now }, uptime: { timeline.uptime }
        )
        let manager = preview.manager
        defer {
            mix.release(CompositionPreviewCover.allCases)
            manager.disarm()
        }
        manager.timeZoneText = timeline.schedule.timeZoneID
        manager.applySchedule()
        XCTAssertEqual(manager.schedule, timeline.schedule)
        preview.output.visualSource = source
        mix.release(covers)
        mix.update(manager, covers: covers, checkedAt: timeline.uptime, lastExpiresAt: timeline.uptime + 1)
        try captureWithoutVisual(preview, to: artifacts)

        manager.setLayer(.visual, enabled: true)
        let mailbox = try XCTUnwrap(preview.output.visuals?.frames)
        let live = CompositionPreviewProbe(preview, mailbox: mailbox, artifacts: artifacts, artifactPrefix: "layers")
        defer {
            let url = artifacts.appendingPathComponent("layers-metrics.txt")
            XCTAssertNoThrow(try live.report.write(to: url, atomically: true, encoding: .utf8))
        }
        let triple = try captureWithVisual(manager, probe: live)
        try crossCue(manager, timeline: timeline, probe: live, from: triple)
        live.assertNoObservedBlackFrames()
        try cutAndResume(preview, timeline: timeline, retiring: mailbox, to: artifacts)
    }

    private func captureWithoutVisual(_ preview: AudienceLocalPreview, to artifacts: URL) throws {
        let manager = preview.manager
        expect([], manager)
        try preview.captureBlack(to: artifacts, named: "layers-none")
        XCTAssertTrue(manager.armed)

        manager.setLayer(.nowPlaying, enabled: true)
        try captureStatic(preview, to: artifacts, stage: "now-playing", covers: covers)
        expect(.nowPlaying, manager)
        XCTAssertFalse(manager.shareTrack, "Layer activation must not grant title or artist sharing.")

        manager.setLayer(.countdown, enabled: true)
        expect([.countdown, .nowPlaying], manager)
        try captureStatic(preview, to: artifacts, stage: "countdown-decks", covers: covers, countdown: "12:34")

        manager.setLayer(.nowPlaying, enabled: false)
        expect(.countdown, manager)
        try captureStatic(preview, to: artifacts, stage: "countdown", countdown: "12:34")
        XCTAssertNil(preview.output.visuals, "A clock or deck layer alone must not start the visual producer.")
    }

    private func captureWithVisual(
        _ manager: AudienceManager, probe: CompositionPreviewProbe
    ) throws -> CompositionPreviewPair {
        expect([.visual, .countdown], manager)
        let clock = try probe.capture("visual-countdown")
        try assertLegible("12:34", in: clock.second.bitmap)

        manager.setLayer(.countdown, enabled: false)
        expect(.visual, manager)
        try probe.capture("visual", sourceOnly: true)

        manager.setLayer(.nowPlaying, enabled: true)
        expect([.visual, .nowPlaying], manager)
        try probe.capture("visual-decks", covers: covers)

        manager.setLayer(.countdown, enabled: true)
        expect(all, manager)
        let triple = try probe.capture("triple", covers: covers)
        try assertLegible("12:34", in: triple.first.bitmap, aboveCards: true)
        try assertLegible("12:34", in: triple.second.bitmap, aboveCards: true)
        return triple
    }

    private func crossCue(
        _ manager: AudienceManager, timeline: LayerPreviewTimeline, probe: CompositionPreviewProbe,
        from triple: CompositionPreviewPair
    ) throws {
        timeline.offset += 1
        manager.tick()
        let ticked = try probe.capture("triple-next-second", covers: covers)
        try assertLegible("12:33", in: ticked.second.bitmap, aboveCards: true)

        timeline.uptime += 2
        manager.tick()
        try probe.assertImmediatelyWithdrawn(.lime, from: triple, stage: "expired-deck")
        let fresh = try probe.capture("triple-expired-deck", covers: [.coral])
        try assertLegible("12:33", in: fresh.second.bitmap, aboveCards: true)

        timeline.offset = 0
        manager.tick()
        XCTAssertEqual(manager.layers, all, "Celebration hides decks without disabling their layer.")
        XCTAssertEqual(manager.visibleLayers, [.visual, .countdown])
        try probe.assertImmediatelyWithdrawn(.coral, from: fresh, stage: "cue")
        let celebration = try probe.capture("celebration", region: .celebrationMargins)
        let yearBox = CGRect(x: 0.27, y: 0.48, width: 0.46, height: 0.31)
        let greetingBox = CGRect(x: 0.22, y: 0.20, width: 0.56, height: 0.16)
        try assertLegible("2027", in: celebration.second.bitmap, region: yearBox)
        try assertLegible("HAPPYNEWYEAR", in: celebration.second.bitmap, region: greetingBox)
    }

    private func cutAndResume(
        _ preview: AudienceLocalPreview, timeline: LayerPreviewTimeline, retiring mailbox: AudienceFrameMailbox,
        to artifacts: URL
    ) throws {
        let manager = preview.manager
        manager.cutToBlack()
        try preview.captureBlack(to: artifacts, named: "layers-cut")
        XCTAssertTrue(manager.cutActive)
        XCTAssertEqual(manager.visibleLayers, [])
        XCTAssertNil(preview.output.visuals)
        XCTAssertNil(mailbox.latest(maxAge: AudienceArtModel.frameMaxAge))

        manager.setLayer(.nowPlaying, enabled: false)
        manager.setLayer(.nowPlaying, enabled: true)
        try preview.captureBlack(to: artifacts, named: "layers-toggled-under-cut")
        XCTAssertTrue(manager.cutActive)
        XCTAssertNil(preview.output.visuals)

        manager.resume()
        let resumed = try XCTUnwrap(preview.output.visuals?.frames)
        XCTAssertFalse(resumed === mailbox)
        let probe = CompositionPreviewProbe(preview, mailbox: resumed, artifacts: artifacts, artifactPrefix: "layers")
        defer {
            let url = artifacts.appendingPathComponent("layers-resumed-metrics.txt")
            XCTAssertNoThrow(try probe.report.write(to: url, atomically: true, encoding: .utf8))
        }
        XCTAssertEqual(manager.layers, all)
        XCTAssertEqual(manager.visibleLayers, [.visual, .nowPlaying])
        let restored = try probe.capture("resumed", covers: [.coral])
        try assertNoCelebration(in: restored.second.bitmap)

        timeline.offset = -1
        manager.tick()
        XCTAssertEqual(manager.visibleLayers, [.visual, .nowPlaying], "Rollback must not restore countdown.")
        timeline.offset = 1
        manager.tick()
        XCTAssertEqual(manager.visibleLayers, [.visual, .nowPlaying], "A cut celebration must not replay.")
        let noReplay = try probe.capture("no-replay", covers: [.coral])
        try assertNoCelebration(in: noReplay.second.bitmap)
        XCTAssertNil(mailbox.latest(maxAge: AudienceArtModel.frameMaxAge))
        try finishBlack(preview, probe: probe, mailbox: resumed, to: artifacts)
    }

    private func finishBlack(
        _ preview: AudienceLocalPreview, probe: CompositionPreviewProbe,
        mailbox: AudienceFrameMailbox, to artifacts: URL
    ) throws {
        let manager = preview.manager
        manager.update(nil)
        XCTAssertEqual(manager.visibleLayers, .visual)
        try probe.capture("resumed-withdrawn", sourceOnly: true)
        manager.setLayer(.nowPlaying, enabled: false)
        manager.setLayer(.visual, enabled: false)
        XCTAssertEqual(manager.layers, .countdown)
        XCTAssertEqual(manager.visibleLayers, [])
        try preview.captureBlack(to: artifacts, named: "layers-ended-countdown")
        manager.setLayer(.countdown, enabled: false)
        expect([], manager)
        try preview.captureBlack(to: artifacts, named: "layers-all-off")
        XCTAssertTrue(manager.armed)
        XCTAssertFalse(manager.cutActive)
        XCTAssertNil(mailbox.latest(maxAge: AudienceArtModel.frameMaxAge))
    }

    private func expect(_ expected: AudienceLayers, _ manager: AudienceManager, line: UInt = #line) {
        XCTAssertEqual(manager.layers, expected, line: line)
        XCTAssertEqual(manager.visibleLayers, expected, line: line)
    }

    private func captureStatic(
        _ preview: AudienceLocalPreview, to artifacts: URL, stage: String,
        covers: [CompositionPreviewCover] = [], countdown: String? = nil
    ) throws {
        let width = CompositionPreviewFrame.sampleWidth
        let height = CompositionPreviewFrame.sampleHeight
        // Fixture patch indices run top to bottom, with the next row one width below.
        let lowerThirdStart = width * (height * 2 / 3)
        let bitmap = try XCTUnwrap(AudienceLocalPreview.wait(limit: 5) { () throws -> NSBitmapImageRep? in
            CATransaction.flush()
            let bitmap = try preview.capture()
            let pixels = try PreviewPixels.read(XCTUnwrap(bitmap.cgImage), width: width, height: height, fittingIn: nil)
            guard !pixels.isOpaqueBlack else { return nil }
            for cover in CompositionPreviewCover.allCases {
                let patches = pixels.coverPatches(cover)
                let isVisible = patches.count >= CompositionPreviewFrame.minimumCoverPixels
                guard isVisible == covers.contains(cover) else { return nil }
                if isVisible, patches.contains(where: { $0 < lowerThirdStart }) {
                    return nil
                }
            }
            if let countdown {
                let lines = try recognizedLines(in: bitmap, region: covers.isEmpty ? nil : countdownBand)
                guard lines.contains(countdown) else { return nil }
            }
            return bitmap
        }, "\(stage): the static backing must show expected covers in the lower third and the expected clock.")
        try preview.save(bitmap, to: artifacts, named: "layers-\(stage)")
    }

    private func assertLegible(
        _ text: String, in bitmap: NSBitmapImageRep, aboveCards: Bool = false, region: CGRect? = nil
    ) throws {
        let lines = try recognizedLines(in: bitmap, region: aboveCards ? countdownBand : region)
        XCTAssertTrue(lines.contains(text), "Expected legible \(text) in the AppKit backing; detected \(lines).")
    }

    private func assertNoCelebration(in bitmap: NSBitmapImageRep) throws {
        let lines = try recognizedLines(in: bitmap)
        XCTAssertFalse(lines.contains("HAPPYNEWYEAR"), "The backing kept the ended celebration; detected \(lines).")
    }

    private func recognizedLines(in bitmap: NSBitmapImageRep, region: CGRect? = nil) throws -> [String] {
        let image = try XCTUnwrap(bitmap.cgImage)
        let input: CGImage
        if let region {
            // Convert Vision's lower-left coordinates to top-down image pixels before cropping.
            let width = CGFloat(image.width)
            let height = CGFloat(image.height)
            let pixels = CGRect(
                x: region.minX * width, y: (1 - region.maxY) * height,
                width: region.width * width, height: region.height * height
            ).integral
            input = try XCTUnwrap(image.cropping(to: pixels), "Cannot crop the AppKit backing for OCR.")
        } else {
            input = image
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: input, options: [:]).perform([request])
        return (request.results ?? []).compactMap { observation in
            observation.topCandidates(1).first?.string.uppercased().filter { !$0.isWhitespace }
        }
    }
}

@MainActor
private final class LayerPreviewTimeline {
    let schedule: AudienceSchedule
    private let cue: Date
    var offset: TimeInterval = -754
    var uptime: TimeInterval = 100

    var now: Date {
        cue.addingTimeInterval(offset)
    }

    init() throws {
        let schedule = AudienceSchedule(timeZoneID: "UTC", latencyMilliseconds: 0)
        self.schedule = schedule
        cue = try XCTUnwrap(schedule.cue)
    }
}
