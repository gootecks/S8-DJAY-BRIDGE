import AppKit
@testable import DJRig
import QuartzCore
import XCTest

@MainActor
final class AudienceHostTests: XCTestCase {
    func testLocalVisualMovesBehindCompositionAndSurvivesImmediateArtworkWithdrawal() throws {
        let preview = try AudienceLocalPreview()
        defer { preview.manager.disarm() }
        let output = preview.output
        let image = try CompositionPreviewCover.magenta.image()
        var track = PublicTrack(title: "Test", artist: "", artwork: image, deck: 1)

        output.present(.visual)
        _ = try XCTUnwrap(AudienceLocalPreview.wait(limit: 2) {
            CATransaction.flush()
            return try hasBackdrop(in: sampledPixels(preview.capture())) ? true : nil
        })
        output.present(composition(track: track))
        let first = try overlayFrame(in: preview)
        _ = try overlayFrame(in: preview, differentFrom: first)

        track.artwork = nil
        output.present(composition(track: track))
        let withdrawn = try sampledPixels(preview.capture())
        XCTAssertEqual(leftCoverPixels(in: withdrawn), 0, "Artwork revocation cannot wait for SwiftUI.")
        XCTAssertTrue(hasBackdrop(in: withdrawn), "The backdrop must not flash black on revocation.")

        output.present(.visual)
        XCTAssertTrue(try hasBackdrop(in: sampledPixels(preview.capture())), "Returning to Visual keeps the backing.")
        output.present(.blackout)
        XCTAssertTrue(try sampledPixels(preview.capture()).isOpaqueBlack, "Cut must be black before a render.")
    }

    func testTurningOffVisualFlushesThePublicSurfaceAndKeepsTheTrack() throws {
        let preview = try AudienceLocalPreview()
        defer { preview.manager.disarm() }
        let artwork = try CompositionPreviewCover.magenta.image()
        let track = PublicTrack(title: "Test", artist: "", artwork: artwork, deck: 1)
        preview.output.present(composition(track: track))
        _ = try overlayFrame(in: preview)

        let surface = try XCTUnwrap(preview.window.contentView)
        surface.needsDisplay = true
        preview.output.present(composition(track: track, visual: false))
        XCTAssertFalse(surface.needsDisplay, "The surface display pass cannot wait for the run loop.")
        let remaining = try sampledPixels(preview.capture())
        XCTAssertFalse(hasBackdrop(in: remaining))
        XCTAssertGreaterThanOrEqual(leftCoverPixels(in: remaining), 12, "The authorized card must stay visible.")
    }

    func testMutingOneDeckImmediatelyRemovesItWithoutBlankingItsCompanion() throws {
        let preview = try AudienceLocalPreview()
        defer { preview.manager.disarm() }
        let mutedArt = try CompositionPreviewCover.magenta.image()
        let survivingArt = try CompositionPreviewCover.lime.image()
        let survivor = PublicTrack(title: "", artist: "", artwork: survivingArt, deck: 2)
        var mixed = PublicTrack(title: "", artist: "", artwork: mutedArt, deck: 1, companions: [survivor])
        preview.output.present(composition(track: mixed, visual: false))
        _ = try XCTUnwrap(AudienceLocalPreview.wait(limit: 2) { () throws -> Bool? in
            CATransaction.flush()
            let pixels = try sampledPixels(preview.capture())
            return coverPixels(.magenta, in: pixels) >= 12 && coverPixels(.lime, in: pixels) >= 12 ? true : nil
        }, "Both fixture covers must be visible before muting a deck.")

        mixed.weight = 0
        preview.output.present(composition(track: mixed, visual: false))
        // Do not service the run loop between withdrawal and reading the actual window backing.
        let updated = try sampledPixels(preview.capture())
        XCTAssertEqual(coverPixels(.magenta, in: updated), 0, "The muted deck must leave before present returns.")
        XCTAssertGreaterThanOrEqual(coverPixels(.lime, in: updated), 12, "An authorized companion must stay visible.")
    }

    func testExpiredExternalFrameImmediatelyYieldsToSafeLocalRaster() throws {
        let fallback = try fixtureArtwork(red: 0, green: 1, blue: 0)
        let external = try fixtureArtwork()
        let model = AudienceArtModel(renderer: { _ in fallback })
        defer { model.stop() }
        var time = Date(timeIntervalSinceReferenceDate: 0)
        let mailbox = AudienceFrameMailbox(now: { time })
        let points = CGSize(width: 64, height: 48)
        model.update(scene: .visual, points: points, scale: 1, frames: mailbox)
        _ = try XCTUnwrap(AudienceLocalPreview.wait(limit: 2) {
            model.image === fallback ? true : nil
        })
        XCTAssertTrue(mailbox.offer(external))
        _ = try XCTUnwrap(AudienceLocalPreview.wait(limit: 2) {
            model.image === external ? true : nil
        })

        time = time.addingTimeInterval(AudienceArtModel.frameMaxAge + 0.1)
        model.update(scene: .visual, points: points, scale: 2, frames: mailbox)
        XCTAssertNil(mailbox.latest(maxAge: AudienceArtModel.frameMaxAge))
        XCTAssertTrue(model.image === fallback, "Expiry must not retain stale external pixels or flash black.")
    }

    func testResizeAndOverlayUpdatesDoNotRestartTheProducerButCutAndCloseDoRetireIt() throws {
        let (output, window) = try openPrivatePreview()
        defer { output.close() }
        output.visualSource = .syphon(UUID().uuidString)
        output.present(.visual)
        let live = try XCTUnwrap(output.visuals?.frames)
        let image = try fixtureArtwork()
        XCTAssertTrue(live.offer(image))

        var track = PublicTrack(title: "", artist: "", artwork: image, deck: 1)
        output.present(composition(track: track))
        window.setContentSize(NSSize(width: 800, height: 500))
        track.weight = 0.5
        output.present(composition(track: track))
        let resized = try capture(window)
        XCTAssertEqual(Double(resized.pixelsWide) / Double(resized.pixelsHigh), 1.6, accuracy: 0.01)
        output.present(.visual)
        XCTAssertTrue(output.visuals?.frames === live)
        XCTAssertTrue(live.latest(maxAge: .infinity) === image)

        output.present(composition(track: track))
        output.present(.blackout)
        XCTAssertTrue(try sampledPixels(capture(window)).isOpaqueBlack)
        XCTAssertNil(output.visuals)
        XCTAssertFalse(live.offer(image), "No late frame can revive the retired mailbox.")
        output.present(composition(track: track))
        let resumed = try XCTUnwrap(output.visuals?.frames)
        XCTAssertFalse(resumed === live)
        window.close()
        XCTAssertFalse(output.active)
        XCTAssertNil(output.visuals)
        XCTAssertNil(window.contentView)
        XCTAssertFalse(resumed.offer(image))
    }

    func testOfflineRendererFailsClosedForComposition() {
        let track = PublicTrack(title: "Test", artist: "", deck: 1)
        let request = AudienceArtRequest(scene: composition(track: track), width: 96, height: 54, phase: 0)
        XCTAssertNil(AudienceArtRenderer.render(request))
    }

    private func composition(track: PublicTrack, visual: Bool = true) -> PublicScene {
        .composition(AudienceComposition(visual: visual, track: track, layout: .fixed))
    }

    private func openPrivatePreview() throws -> (AudienceOutput, NSWindow) {
        _ = NSApplication.shared
        var shown: NSWindow?
        let output = AudienceOutput(orderWindow: { window in
            window.alphaValue = 0
            window.ignoresMouseEvents = true
            window.sharingType = .none
            window.orderBack(nil)
            shown = window
        })
        output.open(display: nil)
        return try (output, XCTUnwrap(shown))
    }

    private func capture(_ window: NSWindow) throws -> NSBitmapImageRep {
        let view = try XCTUnwrap(window.contentView)
        view.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap
    }

    private func overlayFrame(
        in preview: AudienceLocalPreview, differentFrom previous: PreviewPixels? = nil
    ) throws -> PreviewPixels {
        try XCTUnwrap(AudienceLocalPreview.wait(limit: 2) {
            CATransaction.flush()
            let pixels = try sampledPixels(preview.capture())
            guard hasBackdrop(in: pixels), leftCoverPixels(in: pixels) >= 12 else { return nil }
            if let previous, !backdropPixels(in: pixels).contains(where: { pixels.delta(to: previous, at: $0) > 48 }) {
                return nil
            }
            return pixels
        }, "The live backing should show the permitted artwork and motion together.")
    }

    private func sampledPixels(_ bitmap: NSBitmapImageRep) throws -> PreviewPixels {
        try PreviewPixels.read(
            XCTUnwrap(bitmap.cgImage), width: CompositionPreviewFrame.sampleWidth,
            height: CompositionPreviewFrame.sampleHeight, fittingIn: nil
        )
    }

    private func backdropPixels(in pixels: PreviewPixels) -> some Sequence<Int> {
        let width = CompositionPreviewFrame.sampleWidth
        // Deck A's overlay is on the left; only the right half can prove backdrop motion.
        return (0 ..< pixels.pixelCount).lazy.filter { $0 % width >= width / 2 }
    }

    private func hasBackdrop(in pixels: PreviewPixels) -> Bool {
        backdropPixels(in: pixels).contains { pixels.rgb(at: $0).max() > 20 }
    }

    private func leftCoverPixels(in pixels: PreviewPixels) -> Int {
        // With text, Deck A's artwork sits outside the outermost generated visual ring.
        coverPixels(.magenta, in: pixels, leftOf: CompositionPreviewFrame.sampleWidth / 5)
    }

    private func coverPixels(
        _ cover: CompositionPreviewCover, in pixels: PreviewPixels, leftOf edge: Int? = nil
    ) -> Int {
        let width = CompositionPreviewFrame.sampleWidth
        return (0 ..< pixels.pixelCount).reduce(into: 0) { count, pixel in
            if pixel % width < (edge ?? width), pixels.hasColor(cover, at: pixel) {
                count += 1
            }
        }
    }

    private func fixtureArtwork(red: CGFloat = 1, green: CGFloat = 0, blue: CGFloat = 1) throws -> CGImage {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(red: red, green: green, blue: blue, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
        return try XCTUnwrap(context.makeImage())
    }
}
