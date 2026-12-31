import AppKit
@testable import DJRig
import XCTest

/// Opt-in, local-only capture of a running trusted visual source and manufactured public deck layers.
@MainActor
final class AudienceCompositionPreviewTests: XCTestCase {
    private let four: [CompositionPreviewCover] = [.coral, .lime, .blue, .magenta]

    func testCompositionKeepsRealPreviewMovingAcrossLayoutsAndWithdrawal() throws {
        let (source, artifacts) = try AudienceLocalPreview.trustedEnvironment()
        let mix = try CompositionPreviewMix()
        let preview = try AudienceLocalPreview(playback: mix.playback)
        let manager = preview.manager
        defer {
            mix.release(CompositionPreviewCover.allCases)
            manager.disarm()
        }
        XCTAssertEqual(preview.window.contentView?.bounds.size, CGSize(width: 640, height: 360))
        preview.output.visualSource = source
        manager.setLayer(.visual, enabled: true)
        manager.setLayer(.nowPlaying, enabled: true)

        let live = try XCTUnwrap(preview.output.visuals?.frames)
        let probe = CompositionPreviewProbe(preview, mailbox: live, artifacts: artifacts)
        let metrics = artifacts.appendingPathComponent("composition-metrics.txt")
        var restoration: CompositionPreviewProbe?
        defer {
            let report = "segment=live\n" + probe.report
                + (restoration.map { "segment=after_cut\n" + $0.report } ?? "")
            XCTAssertNoThrow(try report.write(to: metrics, atomically: true, encoding: .utf8))
        }

        try probe.capture("idle", sourceOnly: true)
        let fixed = try loadFour(mix, manager: manager, probe: probe)
        let follow = try compareLayouts(fixed: fixed, mix: mix, manager: manager, probe: probe)
        let remaining = try replaceAndExpire(mix, manager: manager, probe: probe, from: follow)

        manager.cutToBlack()
        try preview.captureBlack(to: artifacts, named: "composition-cut")
        XCTAssertNil(preview.output.visuals)
        XCTAssertNil(live.latest(maxAge: AudienceArtModel.frameMaxAge))
        manager.resume()
        let resumed = try XCTUnwrap(preview.output.visuals?.frames)
        XCTAssertFalse(resumed === live, "A black cut must retire the original mailbox.")
        let restored = CompositionPreviewProbe(preview, mailbox: resumed, artifacts: artifacts)
        restoration = restored
        let restoredPair = try restored.capture("restored", covers: remaining)
        manager.update(nil)
        try restored.assertImmediatelyWithdrawn(.yellow, from: restoredPair, stage: "withdrawn")
        try restored.capture("withdrawn", sourceOnly: true)
        XCTAssertNil(live.latest(maxAge: AudienceArtModel.frameMaxAge))
    }

    private func loadFour(
        _ mix: CompositionPreviewMix, manager: AudienceManager, probe: CompositionPreviewProbe
    ) throws -> CompositionPreviewPair {
        manager.setShareTrack(true)
        mix.update(manager, covers: [.coral])
        let composing = switch manager.scene {
        case .composition: true
        default: false
        }
        XCTAssertTrue(composing, "A pending cover with public text must use the real compositor.")
        let loading = try probe.capture("cover-loading", requiresText: true)
        manager.setShareTrack(false)
        try probe.assertImmediatelyWithdrewText(from: loading)
        try probe.capture("text-withdrawn", sourceOnly: true)
        manager.setShareTrack(true)
        mix.release(four)
        for (index, stage) in ["one", "two", "three"].enumerated() {
            let covers = Array(four.prefix(index + 1))
            mix.update(manager, covers: covers)
            try probe.capture(stage, covers: covers)
        }
        mix.update(manager, covers: four)
        return try probe.capture("fixed", covers: four)
    }

    private func compareLayouts(
        fixed: CompositionPreviewPair, mix: CompositionPreviewMix,
        manager: AudienceManager, probe: CompositionPreviewProbe
    ) throws -> CompositionPreviewPair {
        manager.selectLayout(.dominant)
        let dominant = try probe.capture("dominant", covers: [.coral])
        XCTAssertGreaterThan(try dominant.center(of: .coral).x - fixed.center(of: .coral).x, 0.10)
        mix.update(manager, covers: four, rank: .tied)
        try probe.capture("dominant-tie", covers: [.coral])
        mix.update(manager, covers: four, rank: .reversed)
        try probe.capture("dominant-reversed", covers: [.lime])

        mix.update(manager, covers: four)
        manager.selectLayout(.split)
        let split = try probe.capture("split", covers: four)
        XCTAssertGreaterThan(try abs(split.center(of: .coral).y - fixed.center(of: .coral).y), 0.06)
        mix.update(manager, covers: four, rank: .reversed)
        let reversed = try probe.capture("split-reversed", covers: four)
        for cover in four {
            let before = try split.center(of: cover)
            let after = try reversed.center(of: cover)
            XCTAssertEqual(before.x, after.x, accuracy: 0.07, "Reversing rank swapped the Split columns.")
            XCTAssertEqual(before.y, after.y, accuracy: 0.07, "Reversing rank moved a Split cover between rows.")
        }

        mix.update(manager, covers: four)
        manager.selectLayout(.follow)
        let follow = try probe.capture("follow", covers: four)
        // Cross several 96×54 sampling cells so antialiasing at an edge cannot dominate the size change.
        mix.update(manager, covers: four, firstFader: 0.12)
        let low = try probe.capture("follow-low", covers: four)
        let larger = try XCTUnwrap(follow.covers[.coral]?.count)
        let smaller = try XCTUnwrap(low.covers[.coral]?.count)
        XCTAssertGreaterThan(larger * 4, smaller * 5, "Moving the line fader alone should resize its cover.")
        return low
    }

    private func replaceAndExpire(
        _ mix: CompositionPreviewMix, manager: AudienceManager, probe: CompositionPreviewProbe,
        from original: CompositionPreviewPair
    ) throws -> [CompositionPreviewCover] {
        let changed: [CompositionPreviewCover] = [.yellow, .lime, .blue, .magenta]
        mix.update(manager, covers: changed)
        try probe.assertImmediatelyWithdrawn(.coral, from: original, stage: "replacement")
        try probe.capture("replacement-loading", covers: Array(changed.dropFirst()))
        mix.release([.yellow])
        let replaced = try probe.capture("replacement", covers: changed)

        // Refresh the same mix with an expiring D, then let the production tick withdraw just D.
        let checkedAt = ProcessInfo.processInfo.systemUptime
        mix.update(manager, covers: changed, checkedAt: checkedAt, lastExpiresAt: checkedAt.nextUp)
        manager.tick()
        try probe.assertImmediatelyWithdrawn(.magenta, from: replaced, stage: "expired")
        let remaining = Array(changed.dropLast())
        try probe.capture("expired", covers: remaining)
        return remaining
    }
}
