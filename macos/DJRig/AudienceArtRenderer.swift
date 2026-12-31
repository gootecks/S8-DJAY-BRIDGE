import CoreGraphics
import Foundation

/// Pure CoreGraphics drawing of one public scene. Thread-agnostic, no shared state, no I/O; every
/// failure returns nil (the canvas then stays black).
enum AudienceArtRenderer {
    static func render(_ request: AudienceArtRequest) -> CGImage? {
        // AppKit composites the overlay and backdrop; an offline render must not omit either.
        if case .composition = request.scene {
            return nil
        }
        let limit = AudienceFrameMailbox.maxDimension
        guard (AudienceArtRequest.minDimension ... limit).contains(request.width),
              (AudienceArtRequest.minDimension ... limit).contains(request.height),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil,
                  width: request.width,
                  height: request.height,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: request.width, height: request.height)
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        ctx.fill(bounds)
        ctx.interpolationQuality = .high
        switch request.scene {
        case .composition:
            return nil
        case .blackout:
            break
        case let .nowPlaying(track):
            AudienceArtScenes.nowPlaying(ctx, bounds, track)
        case let .countdown(seconds):
            AudienceArtScenes.countdown(ctx, bounds, seconds)
        case .celebration:
            AudienceArtScenes.celebration(ctx, bounds, request.phase)
        case .visual:
            AudienceArtScenes.visual(ctx, bounds, request.phase, request.frame)
        }
        return ctx.makeImage()
    }
}
