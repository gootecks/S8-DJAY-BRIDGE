import CoreGraphics
@testable import DJRig
import XCTest

final class AudienceFieldTests: XCTestCase {
    func testArtworkTitleAndArtistCanEachBeShownAlone() throws {
        let cover = try makeArtwork()
        let raw = PublicTrack(
            title: "  Title  ", artist: "  Artist  ", artwork: cover, weight: 0.25, deck: 3, lineFader: 0.5
        )
        let track = try XCTUnwrap(AudienceFeed.clean(track: raw, limit: 80))
        let artwork = try XCTUnwrap(track.filtered(artwork: true, title: false, artist: false))
        XCTAssertEqual(artwork, track.artworkOnly)
        XCTAssertTrue(artwork.artwork === cover)
        XCTAssertEqual(artwork.lineFader, 0.5)
        XCTAssertEqual(artwork.weight, 0.25)
        XCTAssertEqual(artwork.deck, 3)
        XCTAssertEqual(artwork.title, "")
        XCTAssertEqual(artwork.artist, "")

        XCTAssertEqual(track.filtered(artwork: false, title: true, artist: false), PublicTrack(
            title: "Title", artist: "", weight: 0.25, deck: 3, lineFader: 0.5
        ))
        XCTAssertEqual(track.filtered(artwork: false, title: false, artist: true), PublicTrack(
            title: "", artist: "Artist", weight: 0.25, deck: 3, lineFader: 0.5
        ))
        XCTAssertNil(track.filtered(artwork: false, title: false, artist: false))
    }

    func testArtistOnlyPromotesFirstNonemptyDeckWithoutReorderingOtherDecks() throws {
        let raw = PublicTrack(title: "First", artist: "file:///private", deck: 1, companions: [
            PublicTrack(title: "", artist: "  Second  ", weight: 0.25, deck: 2, lineFader: 0.5),
            PublicTrack(title: "Third", artist: "", deck: 3),
            PublicTrack(title: "Fourth", artist: "Last", weight: 0.75, deck: 4, lineFader: 0.75)
        ])
        let clean = try XCTUnwrap(AudienceFeed.clean(track: raw, limit: 80))
        let filtered = try XCTUnwrap(clean.filtered(artwork: false, title: false, artist: true))
        XCTAssertEqual(filtered, PublicTrack(
            title: "", artist: "Second", weight: 0.25, deck: 2, lineFader: 0.5,
            companions: [PublicTrack(title: "", artist: "Last", weight: 0.75, deck: 4, lineFader: 0.75)]
        ))
    }

    func testArtistOnlyNeverPublishesAMediaFilenameEvenWithInvisibleNoise() throws {
        let filenames = [
            "x.mkv", "x.avi", "x.WEBM", "x.aifc", "x.caf", "x.ape", "x.wv", "x.m4b", "x.ac3", "x.mid",
            "x.dsf", "x.mp2", "club night.mov", "cover (night.m4v)", "x.m\u{200D}kv", "x.we\u{200C}bm",
            "x.m\u{00AD}p2", "x.a\u{FE0F}c3"
        ]
        for filename in filenames {
            let raw = PublicTrack(title: "Safe Title", artist: filename)
            let track = try XCTUnwrap(AudienceFeed.clean(track: raw, limit: 80))
            XCTAssertNil(track.filtered(artwork: false, title: false, artist: true), filename)
        }
    }

    @MainActor
    func testPlaybackPublishesAChannelRideEvenWhenTheEffectiveWeightDoesNotChange() throws {
        let playback = AudiencePlayback { _ in nil }
        let first = PublicTrack(title: "First", artist: "Artist", weight: 0.25, deck: 1, lineFader: 0.5)
        let second = PublicTrack(title: "First", artist: "Artist", weight: 0.25, deck: 1, lineFader: 0.25)
        playback.update(AudienceFeed.Selection(
            layers: [.init(track: first, recording: nil, expiresAt: 11)], checkedAt: 10
        ))
        XCTAssertTrue(playback.update(AudienceFeed.Selection(
            layers: [.init(track: second, recording: nil, expiresAt: 11.1)], checkedAt: 10.1
        )))
        let current = try XCTUnwrap(playback.current(sharing: true, at: 10.1))
        XCTAssertTrue(current.matchesContent(of: first), "a channel ride must not invalidate the same art or text")
        XCTAssertEqual(current.weight, first.weight)
        XCTAssertEqual(current.lineFader, 0.25)
    }

    private func makeArtwork() throws -> CGImage {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        return try XCTUnwrap(context.makeImage())
    }
}
