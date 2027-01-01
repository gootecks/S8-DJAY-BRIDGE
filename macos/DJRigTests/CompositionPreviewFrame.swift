import AppKit
import XCTest

enum CompositionPreviewMatchRegion: Equatable {
    case backing, celebrationMargins

    var pixels: [Int] {
        let width = CompositionPreviewFrame.sampleWidth
        let height = CompositionPreviewFrame.sampleHeight
        let all = 0 ..< width * height
        switch self {
        case .backing:
            return Array(all)
        case .celebrationMargins:
            // Keep the original 2/54 and 4/96 margins, safely outside the celebration's 5% inset.
            let marginRows = height / 27
            let marginColumns = width / 24
            return all.filter { pixel in
                let (row, column) = pixel.quotientAndRemainder(dividingBy: width)
                return row < marginRows || row >= height - marginRows
                    || column < marginColumns || column >= width - marginColumns
            }
        }
    }

    func minimumMatches(in count: Int) -> Int {
        switch self {
        case .backing: count / 3
        case .celebrationMargins: count * 9 / 10
        }
    }

    func minimumMovingPixels(in count: Int) -> Int {
        switch self {
        case .backing: count / 200
        case .celebrationMargins: count / 50
        }
    }
}

struct CompositionPreviewFrame {
    static let sampleWidth = 288
    static let sampleHeight = 162
    static let minimumCoverPixels = 12

    let bitmap: NSBitmapImageRep
    let backing: PreviewPixels
    let source: PreviewPixels
    let matchedPixels: Int

    var sourceOnly: Bool {
        matchedPixels >= backing.pixelCount * 4 / 5 && backing.distance(to: source) <= 8
    }

    /// Motion must exist at the same locations in successive live source and backing images.
    /// Changing text, a moving card, and a changing local fallback are not evidence of source motion.
    func showsMotion(from previous: Self, over pixels: [Int], in region: CompositionPreviewMatchRegion) -> Bool {
        let minimum = region.minimumMovingPixels(in: pixels.count)
        var moving = 0
        for pixel in pixels where backing.agrees(with: source, at: pixel)
            && previous.backing.agrees(with: previous.source, at: pixel)
            && backing.delta(to: previous.backing, at: pixel) >= 48
            && source.delta(to: previous.source, at: pixel) >= 48
        {
            if region == .celebrationMargins,
               backing.motionError(
                   since: previous.backing, source: source, previousSource: previous.source, at: pixel
               ) > 36
            {
                continue
            }
            moving += 1
            if moving >= minimum {
                return true
            }
        }
        return false
    }

    func persistentCover(_ cover: CompositionPreviewCover, since previous: Self) -> Set<Int> {
        backing.coverPatches(cover) { pixel in
            backing.delta(to: previous.backing, at: pixel) <= 36
                && backing.delta(to: source, at: pixel) > 60
                && previous.backing.delta(to: previous.source, at: pixel) > 60
                && previous.backing.hasColor(cover, at: pixel)
        }
    }

    func persistentTextPixels(since previous: Self) -> [Int] {
        (0 ..< backing.pixelCount).filter { pixel in
            backing.delta(to: previous.backing, at: pixel) <= 36
                && showsLightText(at: pixel) && previous.showsLightText(at: pixel)
        }
    }

    private func showsLightText(at pixel: Int) -> Bool {
        guard backing.delta(to: source, at: pixel) > 60 else { return false }
        let color = backing.rgb(at: pixel)
        return color.min() > 135 && color.max() - color.min() < 34
    }
}

struct CompositionPreviewPair {
    let first: CompositionPreviewFrame
    let second: CompositionPreviewFrame
    let covers: [CompositionPreviewCover: Set<Int>]

    func center(of cover: CompositionPreviewCover) throws -> CGPoint {
        let pixels = try XCTUnwrap(covers[cover], "Expected to see a fixture cover in the backing.")
        let width = CompositionPreviewFrame.sampleWidth
        let height = CompositionPreviewFrame.sampleHeight
        let sum = pixels.reduce(into: CGPoint.zero) { point, pixel in
            point.x += CGFloat(pixel % width)
            point.y += CGFloat(pixel / width)
        }
        return CGPoint(x: sum.x / CGFloat(pixels.count * width), y: sum.y / CGFloat(pixels.count * height))
    }
}

extension PreviewPixels {
    var pixelCount: Int {
        rgba.count / 4
    }

    func rgb(at pixel: Int) -> SIMD3<Int> {
        let index = pixel * 4
        return SIMD3(Int(rgba[index]), Int(rgba[index + 1]), Int(rgba[index + 2]))
    }

    func delta(to other: Self, at pixel: Int) -> Int {
        delta(to: other, from: pixel, at: pixel)
    }

    private func delta(to other: Self, from pixel: Int, at otherPixel: Int) -> Int {
        let index = pixel * 4
        let target = otherPixel * 4
        return abs(Int(rgba[index]) - Int(other.rgba[target]))
            + abs(Int(rgba[index + 1]) - Int(other.rgba[target + 1]))
            + abs(Int(rgba[index + 2]) - Int(other.rgba[target + 2]))
    }

    func agrees(with other: Self, at pixel: Int) -> Bool {
        delta(to: other, at: pixel) <= 36
    }

    func motionError(since previous: Self, source: Self, previousSource: Self, at pixel: Int) -> Int {
        let change = rgb(at: pixel) &- previous.rgb(at: pixel)
        let sourceChange = source.rgb(at: pixel) &- previousSource.rgb(at: pixel)
        let error = change &- sourceChange
        return abs(error.x) + abs(error.y) + abs(error.z)
    }

    func hasColor(_ cover: CompositionPreviewCover, at pixel: Int) -> Bool {
        let color = rgb(at: pixel)
        return cover.matches(red: color.x, green: color.y, blue: color.z)
    }

    func containsCover(_ cover: CompositionPreviewCover) -> Bool {
        coverPatches(cover).count >= CompositionPreviewFrame.minimumCoverPixels
    }

    /// Fixture interiors are flat 2D patches, unlike strokes, tinted video or antialiased edges.
    func coverPatches(_ cover: CompositionPreviewCover, matching: (Int) -> Bool = { _ in true }) -> Set<Int> {
        let width = CompositionPreviewFrame.sampleWidth
        var visible: Set<Int> = []
        for pixel in 0 ..< pixelCount - width where (pixel + 1) % width != 0 {
            guard hasColor(cover, at: pixel), matching(pixel) else { continue }
            let right = pixel + 1
            let below = pixel + width
            let corner = below + 1
            if delta(to: self, from: pixel, at: right) <= 24, delta(to: self, from: pixel, at: below) <= 24,
               delta(to: self, from: pixel, at: corner) <= 24, matching(right), matching(below), matching(corner)
            {
                visible.insert(pixel)
                visible.insert(right)
                visible.insert(below)
                visible.insert(corner)
            }
        }
        return visible
    }
}
