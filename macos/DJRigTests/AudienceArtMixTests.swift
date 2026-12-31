import CoreGraphics
@testable import DJRig
import XCTest

final class AudienceArtMixTests: XCTestCase {
    func testFourSlotsBlendIndependentlyAndStayFixedWhenDecksLeave() throws {
        let art = try makeArtwork()
        let deckA = PublicTrack(title: "", artist: "", artwork: art, deck: 1)
        var deckB = PublicTrack(title: "", artist: "", artwork: art, weight: 0.75, deck: 2)
        let deckC = PublicTrack(title: "", artist: "", artwork: art, weight: 0.5, deck: 3)
        let deckD = PublicTrack(title: "", artist: "", artwork: art, weight: 0.25, deck: 4)
        var mix = deckA
        mix.companions = [deckB, deckC, deckD]
        let levels = try slotLevels(mix)
        let strongest = Double(levels[0])
        XCTAssertGreaterThan(strongest, 200)
        XCTAssertEqual(Double(levels[1]), strongest * 0.75, accuracy: 2)
        XCTAssertEqual(Double(levels[2]), strongest * 0.5, accuracy: 2)
        XCTAssertEqual(Double(levels[3]), strongest * 0.25, accuracy: 2)

        deckB.weight = 0.4
        mix.companions = [deckB, deckC, deckD]
        let changed = try slotLevels(mix)
        XCTAssertEqual(Double(changed[1]), strongest * 0.4, accuracy: 2)
        XCTAssertEqual([changed[0], changed[2], changed[3]], [levels[0], levels[2], levels[3]])
        XCTAssertEqual(try slotLevels(deckD), [0, 0, 0, levels[3]])
    }

    func testSharedTextFadesAndMutedCompanionIsNotPublished() throws {
        let publicTrack = PublicTrack(title: "Public", artist: "Artist", deck: 1)
        let muted = PublicTrack(title: "Private", artist: "Private", weight: 0, deck: 2)
        var half = publicTrack
        half.weight = 0.5
        half.companions = [muted]
        let fullPixels = try render(publicTrack)
        let halfPixels = try render(half)
        let fullText = fullPixels.peakRed(x: 64 ..< 150, y: 113 ..< 158)
        let halfText = halfPixels.peakRed(x: 64 ..< 150, y: 113 ..< 158)
        XCTAssertGreaterThan(fullText, 100)
        XCTAssertEqual(Double(halfText), Double(fullText) * 0.5, accuracy: 2)
        XCTAssertEqual(halfPixels.peakRed(x: 160 ..< 320, y: 90 ..< 180), 0)
        XCTAssertEqual(AudienceArtCopy.lines(for: .nowPlaying(half)), ["NOW PLAYING", "Public", "Artist"])
    }

    @MainActor
    func testModelHoldsGainFramesButRejectsRevokedCompanionPictures() throws {
        let model = AudienceArtModel(renderer: { _ in nil })
        let points = CGSize(width: 320, height: 180)
        let picture = try makeArtwork()
        var mix = PublicTrack(title: "Public", artist: "Artist", artwork: picture, deck: 1)
        mix.companions = [PublicTrack(title: "Second", artist: "Artist", artwork: picture, deck: 2)]
        model.update(scene: .nowPlaying(mix), points: points, scale: 1, frames: nil)
        model.accept(1, picture)

        mix.companions[0].weight = 0.4
        model.update(scene: .nowPlaying(mix), points: points, scale: 1, frames: nil)
        XCTAssertTrue(model.image === picture, "a gain-only edit should not flash black")
        model.accept(2, picture)

        mix.companions[0] = try XCTUnwrap(mix.companions[0].artworkOnly)
        let revoked = PublicScene.nowPlaying(mix)
        let beforeUpdate = try XCTUnwrap(model.picture(for: revoked))
        XCTAssertTrue(beforeUpdate.image === picture)
        XCTAssertEqual(beforeUpdate.withheldDecks, [2], "only the revoked companion is hidden, even before update")
        model.update(scene: revoked, points: points, scale: 1, frames: nil)
        model.accept(2, nil)
        let pending = try XCTUnwrap(model.picture(for: revoked))
        XCTAssertTrue(pending.image === picture)
        XCTAssertEqual(pending.withheldDecks, [2], "a superseded frame must not expose the revoked companion")
        model.accept(3, picture)
        XCTAssertEqual(model.picture(for: revoked)?.withheldDecks, [])
    }

    private func makeArtwork() throws -> CGImage {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        try context.setFillColor(XCTUnwrap(CGColor(colorSpace: space, components: [1, 0, 0, 1])))
        context.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        return try XCTUnwrap(context.makeImage())
    }

    private func slotLevels(_ track: PublicTrack) throws -> [UInt8] {
        let pixels = try render(track)
        return [pixels.red(80, 135), pixels.red(240, 135), pixels.red(80, 45), pixels.red(240, 45)]
    }

    private func render(_ track: PublicTrack) throws -> Pixels {
        let request = AudienceArtRequest(scene: .nowPlaying(track), width: 320, height: 180, phase: 0, frame: nil)
        return try Pixels(XCTUnwrap(AudienceArtRenderer.render(request)))
    }
}

private struct Pixels {
    private let data: Data
    private let rowBytes: Int
    private let height: Int

    init(_ image: CGImage) throws {
        data = try XCTUnwrap(image.dataProvider?.data) as Data
        rowBytes = image.bytesPerRow
        height = image.height
    }

    func red(_ column: Int, _ row: Int) -> UInt8 {
        data[(height - 1 - row) * rowBytes + column * 4]
    }

    func peakRed(x columns: Range<Int>, y rows: Range<Int>) -> UInt8 {
        var peak: UInt8 = 0
        for row in rows {
            for column in columns {
                peak = max(peak, red(column, row))
            }
        }
        return peak
    }
}
