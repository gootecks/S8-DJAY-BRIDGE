import Combine
import CoreGraphics
@testable import DJRig
import XCTest

final class AudienceFrameDeliveryTests: XCTestCase {
    private let points = CGSize(width: 64, height: 64)

    @MainActor
    func testExternalBurstPublishesOnlyNewestImageWhenRendererIsUnavailable() throws {
        let first = try makeFrame(red: 0.25)
        let newest = try makeFrame(red: 0.75)
        let mailbox = makeMailbox()
        let model = AudienceArtModel(renderer: { _ in nil })
        let published = expectation(description: "newest external frame published")
        var images: [CGImage] = []
        let subscription = model.$image.compactMap { $0 }.sink { image in
            let firstPublication = !images.contains { $0 === image }
            images.append(image)
            if firstPublication, image === newest {
                published.fulfill()
            }
        }
        defer {
            subscription.cancel()
            model.stop()
        }

        model.update(scene: .visual, points: points, scale: 1, frames: mailbox)
        XCTAssertTrue(mailbox.offer(first))
        XCTAssertTrue(mailbox.offer(newest))
        wait(for: [published], timeout: 1)

        XCTAssertEqual(images.count, 1)
        XCTAssertTrue(model.image === newest)
    }

    @MainActor
    func testExternalFrameBypassesBlockedFallbackAndCannotBeOverwrittenByIt() throws {
        let fallback = try makeFrame(red: 0.25)
        let external = try makeFrame(red: 0.75)
        let mailbox = makeMailbox()
        let entered = expectation(description: "fallback renderer entered")
        entered.assertForOverFulfill = false
        let release = DispatchGroup()
        release.enter()
        let model = AudienceArtModel { _ in
            entered.fulfill()
            _ = release.wait(timeout: .now() + 5)
            return fallback
        }
        let published = expectation(description: "external frame published while renderer is blocked")
        var images: [CGImage] = []
        let subscription = model.$image.compactMap { $0 }.sink { image in
            let firstPublication = !images.contains { $0 === image }
            images.append(image)
            if firstPublication, image === external {
                published.fulfill()
            }
        }
        defer {
            subscription.cancel()
            model.stop()
            release.leave()
        }

        model.update(scene: .visual, points: points, scale: 1, frames: mailbox)
        wait(for: [entered], timeout: 1)
        XCTAssertTrue(mailbox.offer(external))
        wait(for: [published], timeout: 1)
        XCTAssertTrue(model.image === external)

        // Deliver the initial render's result at the model barrier without racing the renderer queue.
        model.accept(1, fallback)
        XCTAssertEqual(images.map { ObjectIdentifier($0) }, [ObjectIdentifier(external)])
        XCTAssertTrue(model.image === external)
    }

    @MainActor
    func testMailboxReplacementAndBlackoutDoNotCarryOldFramesIntoTheNextScene() throws {
        let old = try makeFrame(red: 0.25)
        let current = try makeFrame(red: 0.5)
        let retired = try makeFrame(red: 0.75)
        let countdown = try makeFrame(red: 1)
        let original = makeMailbox()
        let replacement = makeMailbox()
        let model = AudienceArtModel { request in request.scene == .countdown(5) ? countdown : nil }
        let showedOld = expectation(description: "original mailbox frame visible")
        let showedCurrent = expectation(description: "replacement mailbox frame visible")
        let showedCountdown = expectation(description: "next scene's own picture visible")
        var images: [CGImage] = []
        let subscription = model.$image.compactMap { $0 }.sink { image in
            let firstPublication = !images.contains { $0 === image }
            images.append(image)
            guard firstPublication else { return }
            if image === old {
                showedOld.fulfill()
            }
            if image === current {
                showedCurrent.fulfill()
            }
            if image === countdown {
                showedCountdown.fulfill()
            }
        }
        defer {
            subscription.cancel()
            model.stop()
        }

        model.update(scene: .visual, points: points, scale: 1, frames: original)
        XCTAssertTrue(original.offer(old))
        wait(for: [showedOld], timeout: 1)

        XCTAssertTrue(original.offer(retired))
        model.update(scene: .visual, points: points, scale: 1, frames: replacement)
        XCTAssertNil(model.image)
        XCTAssertTrue(original.offer(retired))
        XCTAssertTrue(replacement.offer(current))
        wait(for: [showedCurrent], timeout: 1)

        XCTAssertTrue(replacement.offer(retired))
        model.update(scene: .blackout, points: points, scale: 1, frames: replacement)
        XCTAssertNil(model.image)
        XCTAssertTrue(replacement.offer(retired))
        model.update(scene: .countdown(5), points: points, scale: 1, frames: replacement)
        wait(for: [showedCountdown], timeout: 1)

        XCTAssertEqual(images.map { ObjectIdentifier($0) }, [old, current, countdown].map { ObjectIdentifier($0) })
        XCTAssertTrue(model.image === countdown)
    }

    private func makeMailbox() -> AudienceFrameMailbox {
        AudienceFrameMailbox(now: { Date(timeIntervalSince1970: 1000) })
    }

    private func makeFrame(red: CGFloat) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: red, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
        return try XCTUnwrap(context.makeImage())
    }
}
