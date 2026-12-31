import AppKit
@testable import DJRig
import Metal
import SwiftUI
import XCTest

private final class TestVisual: AudienceVisualProducer {
    var read: () -> AudienceVisualSample

    init(_ read: @escaping () -> AudienceVisualSample) {
        self.read = read
    }

    func sample(at _: TimeInterval) -> AudienceVisualSample {
        read()
    }
}

final class AudienceVisualTests: XCTestCase {
    private func render(_ scene: PublicScene, _ frame: CGImage? = nil) throws -> CGImage {
        try XCTUnwrap(AudienceArtRenderer.render(AudienceArtRequest(
            scene: scene, width: 640, height: 360, phase: 1.25, frame: frame
        )))
    }

    private func png(_ image: CGImage) throws -> Data {
        try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
    }

    func testProducerStallExpiryAndLossReturnToGeneratedScene() throws {
        var now = Date(timeIntervalSince1970: 500)
        let frames = AudienceFrameMailbox(now: { now })
        let input = try render(.celebration)
        let producer = TestVisual { .frame(input) }
        let sampler = AudienceVisualSampler(frames: frames, make: { producer })
        let fallback = try png(render(.visual))
        sampler.tick()
        XCTAssertNotEqual(try png(render(.visual, frames.latest(maxAge: 1))), fallback)
        producer.read = { .waiting }
        now.addTimeInterval(1.1)
        sampler.tick()
        XCTAssertEqual(try png(render(.visual, frames.latest(maxAge: 1))), fallback)
        producer.read = { .frame(input) }
        sampler.tick()
        XCTAssertNotNil(frames.latest(maxAge: 1))
        producer.read = { .lost }
        sampler.tick()
        XCTAssertNil(frames.latest(maxAge: 1))
        producer.read = { .frame(input) }
        sampler.tick()
        XCTAssertNil(frames.latest(maxAge: 1), "never reconnect a retired producer")
    }

    func testSlowReadbackIsNotStampedAsFresh() throws {
        var time = 0.0
        let input = try render(.celebration)
        let frames = AudienceFrameMailbox()
        let producer = TestVisual {
            time += 0.25
            return .frame(input)
        }
        let sampler = AudienceVisualSampler(frames: frames, make: { producer }, now: { time })
        sampler.tick()
        XCTAssertNotNil(frames.latest(maxAge: 1), "a sample at the cutoff is still accepted")

        producer.read = {
            time += 0.5
            return .frame(input)
        }
        sampler.tick()
        XCTAssertNil(frames.latest(maxAge: 1), "a slow sample clears the previous frame too")
    }

    func testReadbackImageKeepsItsBackingAcrossAnotherSample() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Metal unavailable") }
        let queue = try XCTUnwrap(device.makeCommandQueue())
        let aurora = try XCTUnwrap(AudienceAurora(queue: queue))
        let firstSample = autoreleasepool { aurora.sample(at: 2) }
        guard case let .frame(first) = firstSample else { return XCTFail("First Metal readback failed") }
        let firstPixels = try png(first)

        let secondSample = autoreleasepool { aurora.sample(at: 5) }
        guard case let .frame(second) = secondSample else { return XCTFail("Second Metal readback failed") }
        XCTAssertNotEqual(try png(second), firstPixels)
        XCTAssertEqual(try png(first), firstPixels, "the next sample must not overwrite the displayed image")
    }

    func testHungWorkerCannotHoldCountdownOrNowPlaying() {
        let entered = expectation(description: "read started")
        let release = DispatchSemaphore(value: 0)
        let session = AudienceVisuals {
            TestVisual {
                entered.fulfill()
                _ = release.wait(timeout: .now() + 5)
                return .lost
            }
        }
        defer { release.signal() }
        wait(for: [entered], timeout: 2)
        session.stop()
        for scene in [PublicScene.countdown(9), .nowPlaying(nil), .visual] {
            let picture = expectation(description: "\(scene)")
            let renderer = AudienceArtEngine { _, image in
                XCTAssertNotNil(image)
                picture.fulfill()
            }
            renderer.submit(AudienceArtRequest(scene: scene, width: 320, height: 180, phase: 0, frame: nil))
            wait(for: [picture], timeout: 1)
        }
    }

    @MainActor
    func testBlackoutResumeSleepAndRearmNeverReuseAFeed() throws {
        _ = NSApplication.shared
        var preview: NSWindow?
        let output = AudienceOutput { preview = $0 } // Never order the window onto any screen.
        let manager = AudienceManager(output: output)
        defer { manager.shutdown() }
        output.visualSource = .metal
        manager.selectMode(.visual)
        manager.armPreview()
        let first = try XCTUnwrap(output.visuals)
        manager.cutToBlack()
        XCTAssertNil(output.visuals)
        XCTAssertEqual(manager.scene, .blackout)
        XCTAssertFalse(try XCTUnwrap(preview?.contentView) is NSHostingView<PublicCanvas>)
        manager.resume()
        let resumed = try XCTUnwrap(output.visuals)
        XCTAssertFalse(first.frames === resumed.frames)
        manager.selectMode(.nowPlaying)
        XCTAssertNil(output.visuals)
        manager.selectMode(.visual)
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.willSleepNotification, object: nil)
        XCTAssertFalse(manager.armed)
        XCTAssertNil(output.visuals)
        XCTAssertEqual(output.visualSource, .local)
        manager.resume()
        XCTAssertFalse(manager.armed)
        manager.armPreview()
        XCTAssertTrue(manager.armed)
        XCTAssertNil(output.visuals)
    }

    @MainActor
    func testOffscreenMetalAnimationAndRendererLoss() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("Metal unavailable") }
        let queue = try XCTUnwrap(device.makeCommandQueue())
        let aurora = try XCTUnwrap(AudienceAurora(queue: queue))
        guard case let .frame(first) = aurora.sample(at: 2), case let .frame(second) = aurora.sample(at: 5)
        else { return XCTFail("Metal readback failed") }
        let output = OperatorOutput()
        let frames = AudienceFrameMailbox()
        let producer = TestVisual { .frame(first) }
        let sampler = AudienceVisualSampler(frames: frames, make: { producer })
        sampler.tick()
        let metal = try render(.visual, frames.latest(maxAge: 1))
        XCTAssertNotEqual(try png(metal), try png(render(.visual, second)))
        producer.read = { .lost }
        sampler.tick()
        let fallback = try render(.visual, frames.latest(maxAge: 1))
        XCTAssertEqual(try png(fallback), try png(render(.visual)))
        XCTAssertNotEqual(try png(metal), try png(fallback))
        let blackout = try render(.blackout, first)
        for (name, image) in [("metal-aurora", metal), ("fallback", fallback), ("blackout", blackout)] {
            let colors = OperatorHost.colorCount(NSBitmapImageRep(cgImage: image))
            if name == "blackout" {
                XCTAssertEqual(colors, 1)
            } else {
                XCTAssertGreaterThan(colors, 10)
            }
            try output.save(OperatorImage(data: png(image), colors: colors), named: name)
        }
    }
}
