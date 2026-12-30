import CoreGraphics
@testable import DJRig
import XCTest

private final class Collector: @unchecked Sendable {
    private let lock = NSLock()
    private var sequences: [UInt64] = []
    private var pictures: [Bool] = []

    func add(_ sequence: UInt64, _ picture: CGImage?) {
        lock.lock()
        sequences.append(sequence)
        pictures.append(picture != nil)
        lock.unlock()
    }

    var delivered: [UInt64] {
        lock.lock()
        defer { lock.unlock() }
        return sequences
    }

    var hadPicture: [Bool] {
        lock.lock()
        defer { lock.unlock() }
        return pictures
    }
}

private final class Gate: @unchecked Sendable {
    let entered = DispatchSemaphore(value: 0)
    let release = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var calls = 0

    func enter() {
        lock.lock()
        calls += 1
        let first = calls == 1
        lock.unlock()
        guard first else { return }
        entered.signal()
        release.wait()
    }
}

private final class Clock: @unchecked Sendable {
    var date = Date(timeIntervalSince1970: 1000)
}

final class AudienceArtTests: XCTestCase {
    private func request(
        _ scene: PublicScene,
        width: Int = 320,
        height: Int = 180,
        phase: Double = 1.5,
        frame: CGImage? = nil
    ) -> AudienceArtRequest {
        AudienceArtRequest(scene: scene, width: width, height: height, phase: phase, frame: frame)
    }

    private func bytes(_ image: CGImage) -> [UInt8] {
        guard let data = image.dataProvider?.data, let ptr = CFDataGetBytePtr(data) else { return [] }
        return Array(UnsafeBufferPointer(start: ptr, count: CFDataGetLength(data)))
    }

    /// Count of pixels whose colour is not pure black.
    private func litPixels(_ image: CGImage) -> Int {
        let raw = bytes(image)
        let row = image.bytesPerRow
        var count = 0
        for vertical in 0 ..< image.height {
            for horizontal in 0 ..< image.width {
                let base = vertical * row + horizontal * 4
                if raw[base] != 0 || raw[base + 1] != 0 || raw[base + 2] != 0 {
                    count += 1
                }
            }
        }
        return count
    }

    private func solid(_ red: CGFloat, size: Int = 64) -> CGImage? {
        guard let ctx = CGContext(
            data: nil,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.setFillColor(CGColor(red: red, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
        return ctx.makeImage()
    }

    // MARK: Renderer

    func testBlackoutIsEveryPixelBlack() throws {
        let image = try XCTUnwrap(AudienceArtRenderer.render(request(.blackout)))
        XCTAssertEqual(litPixels(image), 0)
        XCTAssertEqual(image.width, 320)
        XCTAssertEqual(image.height, 180)
    }

    func testEveryNonBlackoutSceneDrawsSomethingAndStaysDeterministic() throws {
        let track = PublicTrack(title: "Midnight City", artist: "M83")
        let scenes: [PublicScene] = [.nowPlaying(track), .nowPlaying(nil), .countdown(42), .celebration, .visual]
        for scene in scenes {
            let first = try XCTUnwrap(AudienceArtRenderer.render(request(scene)))
            let second = try XCTUnwrap(AudienceArtRenderer.render(request(scene)))
            XCTAssertGreaterThan(litPixels(first), 100, "\(scene)")
            XCTAssertEqual(bytes(first), bytes(second), "\(scene)")
        }
    }

    func testPortraitAndTinyCanvasesRenderWithoutFailure() {
        let track = PublicTrack(title: String(repeating: "Long title ", count: 30), artist: "Artist")
        XCTAssertNotNil(AudienceArtRenderer.render(request(.nowPlaying(track), width: 180, height: 320)))
        XCTAssertNotNil(AudienceArtRenderer.render(request(.countdown(7200), width: 16, height: 16)))
        XCTAssertNotNil(AudienceArtRenderer.render(request(.countdown(-5))))
    }

    func testUnusableSizesFailInsteadOfCrashing() {
        XCTAssertNil(AudienceArtRenderer.render(request(.countdown(5), width: 0, height: 100)))
        XCTAssertNil(AudienceArtRenderer.render(request(.countdown(5), width: 15, height: 100)))
        XCTAssertNil(AudienceArtRenderer.render(request(.countdown(5), width: 5000, height: 100)))
    }

    func testPixelSizeBoundsAndRejectsDegenerateViews() {
        XCTAssertNil(AudienceArtRequest.pixelSize(points: .zero, scale: 2))
        XCTAssertNil(AudienceArtRequest.pixelSize(points: CGSize(width: CGFloat.nan, height: 10), scale: 2))
        XCTAssertNil(AudienceArtRequest.pixelSize(points: CGSize(width: 100, height: 100), scale: 0))
        let big = AudienceArtRequest.pixelSize(points: CGSize(width: 3840, height: 2160), scale: 2)
        XCTAssertEqual(big?.width, 3840)
        XCTAssertEqual(big?.height, 2160)
        let normal = AudienceArtRequest.pixelSize(points: CGSize(width: 800, height: 450), scale: 1)
        XCTAssertEqual(normal?.width, 800)
    }

    func testCountdownDiffersByValueAndSceneChangesPicture() throws {
        let nine = try XCTUnwrap(AudienceArtRenderer.render(request(.countdown(9))))
        let eight = try XCTUnwrap(AudienceArtRenderer.render(request(.countdown(8))))
        let celebrate = try XCTUnwrap(AudienceArtRenderer.render(request(.celebration)))
        XCTAssertNotEqual(bytes(nine), bytes(eight))
        XCTAssertNotEqual(bytes(eight), bytes(celebrate))
    }

    func testNowPlayingFallbackWithTextVariesDeterministically() throws {
        let first = PublicScene.nowPlaying(PublicTrack(title: "A", artist: "B"))
        let second = PublicScene.nowPlaying(PublicTrack(title: "C", artist: "D"))
        let one = try XCTUnwrap(AudienceArtRenderer.render(request(first)))
        let other = try XCTUnwrap(AudienceArtRenderer.render(request(second)))
        let again = try XCTUnwrap(AudienceArtRenderer.render(request(first)))
        XCTAssertNotEqual(bytes(one), bytes(other))
        XCTAssertEqual(bytes(one), bytes(again))
    }

    func testIdleFallbackUsesCoolArtworkWithNoText() throws {
        let image = try XCTUnwrap(AudienceArtRenderer.render(request(.nowPlaying(nil))))
        let raw = bytes(image)
        let centre = 90 * image.bytesPerRow + 160 * 4
        XCTAssertGreaterThan(raw[centre + 2], raw[centre])
        XCTAssertTrue(AudienceArtCopy.lines(for: .nowPlaying(nil)).isEmpty)
    }
}

extension AudienceArtTests {
    func testNowPlayingFitsEmbeddedArtworkWithAndWithoutSharedText() throws {
        let artwork = try XCTUnwrap(wideArtwork())
        let noText = PublicTrack(title: "", artist: "", artwork: artwork)
        let withText = PublicTrack(title: "Midnight City", artist: "M83", artwork: artwork)
        let cases = [
            (CGSize(width: 320, height: 180), noText, CGPoint(x: 160, y: 90)),
            (CGSize(width: 320, height: 180), withText, CGPoint(x: 67, y: 90)),
            (CGSize(width: 180, height: 320), withText, CGPoint(x: 90, y: 230))
        ]

        for (size, track, centre) in cases {
            let scene = PublicScene.nowPlaying(track)
            let image = try XCTUnwrap(AudienceArtRenderer.render(request(
                scene, width: Int(size.width), height: Int(size.height)
            )))
            let raw = bytes(image)
            func rgb(_ horizontal: Int, _ vertical: Int) -> [UInt8] {
                let row = image.height - 1 - Int(centre.y) - vertical
                let offset = row * image.bytesPerRow + (Int(centre.x) + horizontal) * 4
                return Array(raw[offset ..< offset + 3])
            }

            // Device RGB conversion varies with the active display profile.
            let left = rgb(-35, 0), right = rgb(35, 0)
            XCTAssertGreaterThan(left[0], max(left[1], left[2]), "left edge of the cover is red")
            XCTAssertGreaterThan(right[2], max(right[0], right[1]), "right edge of the cover is blue")
            XCTAssertEqual(rgb(0, -32), [0, 0, 0], "cover is not stretched or filled to the square")
            XCTAssertEqual(rgb(0, 32), [0, 0, 0], "cover is vertically centered")
        }
        XCTAssertTrue(AudienceArtCopy.lines(for: .nowPlaying(noText)).isEmpty)
        XCTAssertEqual(AudienceArtCopy.lines(for: .nowPlaying(withText)), ["NOW PLAYING", "Midnight City", "M83"])
    }

    private func wideArtwork() -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil,
                  width: 80,
                  height: 40,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 40, y: 0, width: 40, height: 40))
        return ctx.makeImage()
    }

    // MARK: Optional frame input

    func testVisualShowsFreshFrameButOtherScenesIgnoreIt() throws {
        let frame = try XCTUnwrap(solid(1))
        let plain = try XCTUnwrap(AudienceArtRenderer.render(request(.visual)))
        let withFrame = try XCTUnwrap(AudienceArtRenderer.render(request(.visual, frame: frame)))
        XCTAssertNotEqual(bytes(plain), bytes(withFrame))
        let countdown = try XCTUnwrap(AudienceArtRenderer.render(request(.countdown(3))))
        let countdownWithFrame = try XCTUnwrap(AudienceArtRenderer.render(request(.countdown(3), frame: frame)))
        XCTAssertEqual(bytes(countdown), bytes(countdownWithFrame))
        let blackout = try XCTUnwrap(AudienceArtRenderer.render(request(.blackout, frame: frame)))
        XCTAssertEqual(litPixels(blackout), 0)
    }

    func testMailboxKeepsOnlyLatestFreshUsableFrame() throws {
        let clock = Clock()
        let box = AudienceFrameMailbox(now: { clock.date })
        XCTAssertNil(box.latest(maxAge: 1))
        let first = try XCTUnwrap(solid(0.2))
        let second = try XCTUnwrap(solid(0.9, size: 80))
        XCTAssertTrue(box.offer(first))
        XCTAssertTrue(box.offer(second))
        XCTAssertEqual(box.latest(maxAge: 1)?.width, 80)
        clock.date.addTimeInterval(2)
        XCTAssertNil(box.latest(maxAge: 1), "stale frame must not be shown")
        clock.date = Date(timeIntervalSince1970: 500)
        XCTAssertNil(box.latest(maxAge: 1), "clock moving backwards is stale, not fresh")
        clock.date = Date(timeIntervalSince1970: 1000)
        XCTAssertNotNil(box.latest(maxAge: 1))
        box.clear()
        XCTAssertNil(box.latest(maxAge: 1))
    }

    func testMailboxRejectsUnusableFramesAndKeepsPrevious() throws {
        let box = AudienceFrameMailbox()
        let good = try XCTUnwrap(solid(0.5))
        XCTAssertTrue(box.offer(good))
        let tiny = try XCTUnwrap(solid(1, size: 4))
        XCTAssertFalse(box.offer(tiny))
        XCTAssertEqual(box.latest(maxAge: 60)?.width, 64)
    }

    // MARK: Engine isolation

    func testSlowRendererNeverBlocksSubmitAndBacklogCoalesces() {
        let gate = Gate()
        let collector = Collector()
        let engine = AudienceArtEngine(
            renderer: { request in
                gate.enter()
                return AudienceArtRenderer.render(request)
            },
            deliver: { collector.add($0, $1) }
        )
        let started = Date()
        engine.submit(request(.countdown(3)))
        XCTAssertEqual(gate.entered.wait(timeout: .now() + 5), .success)
        engine.submit(request(.countdown(2)))
        engine.submit(request(.countdown(1)))
        let last = engine.submit(request(.celebration))
        XCTAssertLessThan(Date().timeIntervalSince(started), 2, "submit must not wait for the renderer")
        XCTAssertEqual(last, 4)
        XCTAssertTrue(collector.delivered.isEmpty)
        gate.release.signal()
        let done = expectation(description: "drained")
        DispatchQueue.global().async {
            while collector.delivered.count < 2 {
                usleep(1000)
            }
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
        XCTAssertEqual(collector.delivered, [1, 4], "only the first in-flight and the newest request render")
    }

    func testFailedRenderIsDeliveredAsNilAndEngineKeepsWorking() {
        let collector = Collector()
        let engine = AudienceArtEngine(
            renderer: { $0.width == 99 ? nil : AudienceArtRenderer.render($0) },
            deliver: { collector.add($0, $1) }
        )
        engine.submit(request(.countdown(1), width: 99))
        let done = expectation(description: "both")
        DispatchQueue.global().async {
            while collector.delivered.isEmpty {
                usleep(1000)
            }
            engine.submit(self.request(.countdown(1)))
            while collector.delivered.count < 2 {
                usleep(1000)
            }
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
        XCTAssertEqual(collector.hadPicture, [false, true])
    }

    // MARK: Model fallback

    @MainActor
    func testModelClearsImmediatelyOnSceneChangeResizeBlackoutAndStop() throws {
        let model = AudienceArtModel(renderer: { _ in nil })
        let size = CGSize(width: 64, height: 64)
        let picture = try XCTUnwrap(solid(1))
        let resized = try XCTUnwrap(solid(1, size: 128))
        let title = PublicTrack(title: "Midnight City", artist: "M83")

        model.update(scene: .nowPlaying(title), points: size, scale: 1, frames: nil)
        model.accept(1, picture)
        XCTAssertNotNil(model.image)
        model.update(scene: .countdown(5), points: size, scale: 1, frames: nil)
        XCTAssertNil(model.image, "entering the countdown clears the track title immediately")
        model.accept(1, picture)
        XCTAssertNil(model.image, "late track art cannot reappear during the countdown")

        model.accept(2, picture)
        XCTAssertNotNil(model.image)
        model.update(scene: .countdown(4), points: size, scale: 2, frames: nil)
        XCTAssertNil(model.image, "a tick that changes pixel size clears the old picture")
        model.accept(2, picture)
        XCTAssertNil(model.image, "late art at the old size cannot reappear")

        model.accept(3, resized)
        XCTAssertNotNil(model.image)
        model.update(scene: .blackout, points: size, scale: 2, frames: nil)
        XCTAssertNil(model.image, "blackout clears immediately")
        model.accept(4, resized)
        XCTAssertNil(model.image, "blackout never shows a picture")

        model.update(scene: .countdown(3), points: size, scale: 2, frames: nil)
        model.accept(4, resized)
        XCTAssertNotNil(model.image)
        model.stop()
        XCTAssertNil(model.image, "stop clears immediately")
        model.accept(5, resized)
        XCTAssertNil(model.image, "stop cannot be undone by a late picture")
    }

    @MainActor
    func testCountdownKeepsLastPictureUntilCurrentRenderCompletes() throws {
        let model = AudienceArtModel(renderer: { _ in nil })
        let size = CGSize(width: 64, height: 64)
        let first = try XCTUnwrap(solid(0.25))
        let stale = try XCTUnwrap(solid(0.5))
        let current = try XCTUnwrap(solid(0.75))

        model.update(scene: .countdown(5), points: size, scale: 1, frames: nil)
        model.accept(1, first)
        XCTAssertTrue(model.image === first)
        model.update(scene: .countdown(4), points: size, scale: 1, frames: nil)
        XCTAssertTrue(model.image === first, "the next tick does not blank the display")
        model.update(scene: .countdown(3), points: size, scale: 1, frames: nil)
        XCTAssertTrue(model.image === first, "another pending tick still shows the last picture")
        model.accept(2, stale)
        XCTAssertTrue(model.image === first, "the superseded tick cannot replace the picture")
        model.accept(3, current)
        XCTAssertTrue(model.image === current, "the current render replaces the held picture")

        model.update(scene: .countdown(2), points: size, scale: 1, frames: nil)
        XCTAssertTrue(model.image === current)
        model.accept(4, nil)
        XCTAssertNil(model.image, "failure of the current render clears the held picture")
    }
}
