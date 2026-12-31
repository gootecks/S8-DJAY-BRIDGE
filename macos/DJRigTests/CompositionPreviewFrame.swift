import AppKit
import XCTest

struct CompositionPreviewFrame {
    static let sampleWidth = 96
    static let sampleHeight = 54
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
    func showsMotion(from previous: Self) -> Bool {
        let minimum = backing.pixelCount / 200
        var moving = 0
        for pixel in 0 ..< backing.pixelCount where backing.agrees(with: source, at: pixel)
            && previous.backing.agrees(with: previous.source, at: pixel)
            && backing.delta(to: previous.backing, at: pixel) >= 48
            && source.delta(to: previous.source, at: pixel) >= 48
        {
            moving += 1
            if moving >= minimum {
                return true
            }
        }
        return false
    }

    func persistentCover(_ cover: CompositionPreviewCover, since previous: Self) -> Set<Int> {
        (0 ..< backing.pixelCount).reduce(into: Set<Int>()) { visible, pixel in
            if backing.delta(to: previous.backing, at: pixel) <= 48,
               showsCover(cover, at: pixel), previous.showsCover(cover, at: pixel)
            {
                visible.insert(pixel)
            }
        }
    }

    func showsCover(_ cover: CompositionPreviewCover, at pixel: Int) -> Bool {
        guard backing.delta(to: source, at: pixel) > 60 else { return false }
        return backing.hasColor(cover, at: pixel)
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
        let index = pixel * 4
        return abs(Int(rgba[index]) - Int(other.rgba[index]))
            + abs(Int(rgba[index + 1]) - Int(other.rgba[index + 1]))
            + abs(Int(rgba[index + 2]) - Int(other.rgba[index + 2]))
    }

    func agrees(with other: Self, at pixel: Int) -> Bool {
        delta(to: other, at: pixel) <= 36
    }

    func hasColor(_ cover: CompositionPreviewCover, at pixel: Int) -> Bool {
        let color = rgb(at: pixel)
        return cover.matches(red: color.x, green: color.y, blue: color.z)
    }
}
