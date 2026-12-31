import AppKit
@testable import DJRig
import QuartzCore
import XCTest

@MainActor
final class CompositionPreviewProbe {
    private static let sourceFreshness: TimeInterval = 0.25
    private static let sampleInterval: TimeInterval = 1.0 / 30

    private let preview: AudienceLocalPreview
    private let mailbox: AudienceFrameMailbox
    private let artifacts: URL
    private let artifactPrefix: String
    private var sources: [(time: TimeInterval, pixels: PreviewPixels)] = []
    private var lastImage: CGImage?
    private var movingBaseline: CompositionPreviewFrame?
    private var baselineRegion: CompositionPreviewMatchRegion?
    private var observedMatch = false
    private var observations: [String] = []
    private var polls = CompositionPreviewIntervals()
    private var offers = CompositionPreviewIntervals()
    private var motion = CompositionPreviewIntervals()
    private var stageOffers = CompositionPreviewIntervals()
    private var stageMotion = CompositionPreviewIntervals()
    private var blackWithLiveSource = 0

    init(
        _ preview: AudienceLocalPreview, mailbox: AudienceFrameMailbox, artifacts: URL,
        artifactPrefix: String = "composition"
    ) {
        self.preview = preview
        self.mailbox = mailbox
        self.artifacts = artifacts
        self.artifactPrefix = artifactPrefix
    }

    var report: String {
        ([
            "scope=mac_preview_appkit_backing_only",
            "intervals=observed_sampling_gaps_include_capture_and_artifact_io_not_source_or_display_frame_rate",
            polls.line("polls"), offers.line("distinct_fresh_mailbox_images"), motion.line("matched_backing_motion"),
            "observed_black_backings_with_nonblack_source_after_first_match=\(blackWithLiveSource)"
        ] + observations).joined(separator: "\n") + "\n"
    }

    @discardableResult
    func capture(
        _ stage: String, covers expected: [CompositionPreviewCover] = [],
        sourceOnly: Bool = false, requiresText: Bool = false,
        region: CompositionPreviewMatchRegion = .backing
    ) throws -> CompositionPreviewPair {
        var first: CompositionPreviewFrame?
        let pixels = region.pixels
        let start = ProcessInfo.processInfo.systemUptime
        let blackAtStart = blackWithLiveSource
        stageOffers = CompositionPreviewIntervals()
        stageMotion = CompositionPreviewIntervals()
        defer {
            let elapsed = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
            observations.append(
                "stage_timing=\(stage) elapsed_including_artifacts_ms=\(elapsed)"
                    + " \(stageOffers.line("distinct_fresh_mailbox_images"))"
                    + " \(stageMotion.line("matched_backing_motion"))"
                    + " black_backings_with_nonblack_source=\(blackWithLiveSource - blackAtStart)"
            )
        }
        let pair = try XCTUnwrap(AudienceLocalPreview.wait(limit: 8) { () throws -> CompositionPreviewPair? in
            guard let next = try sample(region: region, pixels: pixels), !sourceOnly || next.sourceOnly else {
                return nil
            }
            guard let baseline = first else {
                first = next
                return nil
            }
            guard next.showsMotion(from: baseline, over: pixels, in: region) else { return nil }
            if let pair = Self.pair(baseline, next, expected: expected, requiresText: requiresText) {
                return pair
            }
            first = next
            return nil
        }, "\(stage): no pair with the expected overlay and independently moving, matched external backdrop.")
        let elapsed = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
        observations.append(
            "stage=\(stage) pair_wait_ms=\(elapsed) mailbox_continuous=true"
                + " match_region=\(region) sampled_pixels=\(pixels.count)"
                + " matched_pixels=\(pair.first.matchedPixels),\(pair.second.matchedPixels)"
                + " backing_px=\(pair.first.bitmap.pixelsWide)x\(pair.first.bitmap.pixelsHigh)"
        )
        try preview.save(pair.first.bitmap, to: artifacts, named: "\(artifactPrefix)-\(stage)-1")
        try preview.save(pair.second.bitmap, to: artifacts, named: "\(artifactPrefix)-\(stage)-2")
        return pair
    }

    func assertNoObservedBlackFrames() {
        XCTAssertEqual(blackWithLiveSource, 0, "A black backing was sampled while nonblack source frames were fresh.")
    }

    func assertImmediatelyWithdrawn(
        _ cover: CompositionPreviewCover, from pair: CompositionPreviewPair, stage: String
    ) throws {
        try requireSameMailbox()
        // No transaction flush or run-loop turn: old artwork cannot linger while a new view settles.
        let bitmap = try preview.capture()
        let image = try XCTUnwrap(bitmap.cgImage)
        let backing = try Self.pixels(image)
        let previousCover = try XCTUnwrap(pair.covers[cover])
        let remaining = previousCover.reduce(into: 0) { count, pixel in
            if backing.hasColor(cover, at: pixel), backing.delta(to: pair.second.backing, at: pixel) <= 30 {
                count += 1
            }
        }
        XCTAssertLessThan(remaining * 5, previousCover.count, "\(stage) retained the old fixture cover.")
        try preview.save(bitmap, to: artifacts, named: "\(artifactPrefix)-\(stage)-immediate")
    }

    func assertImmediatelyWithdrewText(from pair: CompositionPreviewPair) throws {
        try requireSameMailbox()
        let bitmap = try preview.capture()
        let backing = try Self.pixels(XCTUnwrap(bitmap.cgImage))
        let text = pair.second.persistentTextPixels(since: pair.first)
        let remaining = text.reduce(into: 0) { count, pixel in
            if backing.delta(to: pair.second.backing, at: pixel) <= 30 {
                count += 1
            }
        }
        XCTAssertLessThan(remaining * 2, text.count, "Revoking text sharing left the fixture lettering visible.")
        try preview.save(bitmap, to: artifacts, named: "\(artifactPrefix)-text-withdrawn-immediate")
    }

    private static func pair(
        _ first: CompositionPreviewFrame, _ second: CompositionPreviewFrame,
        expected: [CompositionPreviewCover], requiresText: Bool
    ) -> CompositionPreviewPair? {
        var visible: [CompositionPreviewCover: Set<Int>] = [:]
        for cover in CompositionPreviewCover.allCases {
            let pixels = second.persistentCover(cover, since: first)
            if pixels.count >= CompositionPreviewFrame.minimumCoverPixels {
                visible[cover] = pixels
            }
        }
        guard Set(visible.keys) == Set(expected),
              !requiresText || second.persistentTextPixels(since: first).count >= 4 else { return nil }
        return CompositionPreviewPair(first: first, second: second, covers: visible)
    }

    private func requireSameMailbox() throws {
        _ = try XCTUnwrap(preview.output.visuals?.frames === mailbox ? mailbox : nil,
                          "Changing the overlay must not replace the live mailbox.")
    }

    private func sample(region: CompositionPreviewMatchRegion, pixels: [Int]) throws -> CompositionPreviewFrame? {
        try requireSameMailbox()
        let now = ProcessInfo.processInfo.systemUptime
        guard polls.last.map({ now - $0 >= Self.sampleInterval }) ?? true else { return nil }
        polls.record(now)
        try observeMailbox(at: now, fittingIn: preview.window.frame.size)
        guard !sources.isEmpty else { return nil }
        CATransaction.flush()
        let bitmap = try preview.capture()
        let image = try XCTUnwrap(bitmap.cgImage)
        let backing = try Self.pixels(image)
        let sampledAt = ProcessInfo.processInfo.systemUptime
        let size = CGSize(width: image.width, height: image.height)
        try observeMailbox(at: sampledAt, fittingIn: size)
        if backing.isOpaqueBlack {
            if observedMatch, !sources.isEmpty, sources.allSatisfy({ !$0.pixels.isOpaqueBlack }) {
                blackWithLiveSource += 1
            }
            return nil
        }
        let minimumMatches = region.minimumMatches(in: pixels.count)
        guard let match = bestSource(for: backing, over: pixels, minimumMatches: minimumMatches) else { return nil }
        let frame = CompositionPreviewFrame(bitmap: bitmap, backing: backing, source: match.0, matchedPixels: match.1)
        observedMatch = true
        if baselineRegion != region {
            baselineRegion = region
            movingBaseline = frame
        } else if let baseline = movingBaseline, frame.showsMotion(from: baseline, over: pixels, in: region) {
            motion.record(sampledAt)
            stageMotion.record(sampledAt)
            movingBaseline = frame
        }
        return frame
    }

    private func observeMailbox(at now: TimeInterval, fittingIn size: CGSize) throws {
        sources.removeAll { now - $0.time > Self.sourceFreshness }
        guard let image = mailbox.latest(maxAge: Self.sourceFreshness), lastImage !== image else { return }
        lastImage = image
        offers.record(now)
        stageOffers.record(now)
        try sources.append((now, Self.pixels(image, fittingIn: size)))
    }

    private func bestSource(
        for backing: PreviewPixels, over pixels: [Int], minimumMatches: Int
    ) -> (PreviewPixels, Int)? {
        var best: CompositionPreviewSourceMatch?
        for candidate in sources.reversed() {
            var matches = 0
            var error = 0
            for pixel in pixels {
                let delta = backing.delta(to: candidate.pixels, at: pixel)
                if delta <= 36 {
                    matches += 1
                }
                // Prefer the closest image on near-static content; cap error under opaque overlays.
                error += min(delta, 36)
            }
            guard matches >= minimumMatches else { continue }
            if let best, best.matches > matches || (best.matches == matches && best.error <= error) {
                continue
            }
            best = CompositionPreviewSourceMatch(pixels: candidate.pixels, matches: matches, error: error)
        }
        return best.map { ($0.pixels, $0.matches) }
    }

    private static func pixels(_ image: CGImage, fittingIn size: CGSize? = nil) throws -> PreviewPixels {
        try PreviewPixels.read(
            image, width: CompositionPreviewFrame.sampleWidth,
            height: CompositionPreviewFrame.sampleHeight, fittingIn: size
        )
    }
}

private struct CompositionPreviewSourceMatch {
    let pixels: PreviewPixels
    let matches: Int
    let error: Int
}

private struct CompositionPreviewIntervals {
    private(set) var last: TimeInterval?
    private var count = 0
    private var longest: TimeInterval = 0

    mutating func record(_ now: TimeInterval) {
        if let last {
            longest = max(longest, now - last)
        }
        last = now
        count += 1
    }

    func line(_ name: String) -> String {
        let gap = count >= 2 ? String(Int(longest * 1000)) : "not_observed"
        return "\(name)=\(count) \(name)_max_observed_gap_ms=\(gap)"
    }
}
