import CoreGraphics
@testable import DJRig
import XCTest

/// Test-only palettes, unrelated to any recording or library. The fifth cover replaces the first.
enum CompositionPreviewCover: Int, CaseIterable, Sendable {
    case coral, lime, blue, magenta, yellow

    var identifier: String {
        "preview-fixture-\(rawValue)"
    }

    var title: String {
        switch self {
        case .coral: "Morning Light"
        case .lime: "Garden Echo"
        case .blue: "Quiet River"
        case .magenta: "Violet Sky"
        case .yellow: "Golden Hour"
        }
    }

    private var rgb: SIMD3<Double> {
        switch self {
        case .coral: SIMD3(1, 0.10, 0.10)
        case .lime: SIMD3(0.11, 0.93, 0.11)
        case .blue: SIMD3(0.11, 0.35, 1)
        case .magenta: SIMD3(0.94, 0.10, 0.86)
        case .yellow: SIMD3(0.98, 0.90, 0.11)
        }
    }

    func image() throws -> CGImage {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 96, height: 96, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        let color = rgb
        context.setFillColor(red: color.x, green: color.y, blue: color.z, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 96, height: 96))
        context.setFillColor(red: color.x / 5, green: color.y / 5, blue: color.z / 5, alpha: 1)
        context.fill(CGRect(x: 8, y: 8, width: 21, height: 21))
        return try XCTUnwrap(context.makeImage())
    }

    func matches(red: Int, green: Int, blue: Int) -> Bool {
        // Match the fixture's bright interior under deck opacity, not arbitrary hues in dimmed video.
        let peak = Double(max(red, green, blue))
        guard peak >= 140 else { return false }
        let color = rgb
        let scale = peak / color.max()
        return abs(Double(red) - color.x * scale) <= 20
            && abs(Double(green) - color.y * scale) <= 20
            && abs(Double(blue) - color.z * scale) <= 20
    }
}

/// The production playback loader is gated only at the fixture input; its normal completion,
/// cancellation, replacement, authorization, expiry, and publishing paths stay in use.
@MainActor
final class CompositionPreviewMix {
    enum Rank {
        case forward, tied, reversed

        var weights: [Double] {
            switch self {
            case .forward: [1, 0.92, 0.89, 0.87]
            case .tied: [1, 1, 0.89, 0.87]
            case .reversed: [0.85, 1, 0.91, 0.87]
            }
        }
    }

    let playback: AudiencePlayback
    private let releases: [CompositionPreviewCover: AsyncStream<Void>.Continuation]

    init() throws {
        var fixtures: [String: (image: CGImage, signal: AsyncStream<Void>)] = [:]
        var releases: [CompositionPreviewCover: AsyncStream<Void>.Continuation] = [:]
        for cover in CompositionPreviewCover.allCases {
            let (signal, release) = AsyncStream<Void>.makeStream()
            fixtures[cover.identifier] = try (cover.image(), signal)
            releases[cover] = release
        }
        let inputs = fixtures
        self.releases = releases
        playback = AudiencePlayback { id in
            guard let fixture = inputs[id] else { return nil }
            // Finish the stream to release all loads, including those that have not started yet.
            var signal = fixture.signal.makeAsyncIterator()
            _ = await signal.next()
            return fixture.image
        }
    }

    func release(_ covers: [CompositionPreviewCover]) {
        for cover in covers {
            releases[cover]?.finish()
        }
    }

    func update(
        _ manager: AudienceManager, covers: [CompositionPreviewCover],
        firstFader: Double = 1, rank: Rank = .forward,
        checkedAt: TimeInterval = ProcessInfo.processInfo.systemUptime, lastExpiresAt: TimeInterval = .infinity
    ) {
        let weights = rank.weights
        let faders = [firstFader, 0.82, 0.60, 0.94]
        let layers = covers.enumerated().map { index, cover in
            let deck = index + 1
            let track = PublicTrack(
                title: cover.title, artist: "Preview Ensemble", weight: weights[index],
                deck: deck, lineFader: faders[index]
            )
            let load = RigReadout.ResolvedLoad(session: "preview-fixture", generation: 1, track: cover.identifier)
            let expiry = deck == covers.count ? lastExpiresAt : .infinity
            return AudienceFeed.Layer(track: track, recording: .init(deck: deck, load: load), expiresAt: expiry)
        }
        manager.update(.init(layers: layers, checkedAt: checkedAt))
    }
}
