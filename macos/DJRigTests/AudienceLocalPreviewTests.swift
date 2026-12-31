import AppKit
@testable import DJRig
import QuartzCore
import Syphon
import XCTest

/// Local-only proof with an already-running, trusted visual sender. No app launch or venue display.
@MainActor
final class AudienceLocalPreviewTests: XCTestCase {
    func testExternalVisualChangesAndCutsImmediatelyInMacPreview() throws {
        let (source, artifacts) = try AudienceLocalPreview.trustedEnvironment()
        let preview = try AudienceLocalPreview()
        defer { preview.manager.disarm() }

        try preview.captureBlack(to: artifacts, named: "preview-open")
        preview.output.visualSource = source
        preview.manager.setLayer(.visual, enabled: true)
        let liveMailbox = try XCTUnwrap(preview.output.visuals?.frames)
        let before = try captureMotion(preview, mailbox: liveMailbox, to: artifacts, stage: "live")

        preview.manager.cutToBlack()
        // Do not pump the run loop or flush transactions before checking the cut.
        try preview.captureBlack(to: artifacts, named: "preview-cut")
        XCTAssertNil(preview.output.visuals)
        XCTAssertNil(liveMailbox.latest(maxAge: AudienceArtModel.frameMaxAge))

        preview.manager.resume()
        let resumeMailbox = try XCTUnwrap(preview.output.visuals?.frames)
        XCTAssertFalse(resumeMailbox === liveMailbox, "Resume must use a fresh mailbox.")
        let after = try captureMotion(preview, mailbox: resumeMailbox, to: artifacts, stage: "resume")
        XCTAssertNil(liveMailbox.latest(maxAge: AudienceArtModel.frameMaxAge))

        preview.manager.disarm()
        XCTAssertFalse(preview.output.active)
        XCTAssertFalse(preview.window.isVisible)
        XCTAssertNil(preview.window.contentView)
        XCTAssertNil(preview.output.visuals)
        XCTAssertNil(resumeMailbox.latest(maxAge: AudienceArtModel.frameMaxAge))

        let metrics = "scope=mac_preview_appkit_backing_only\n\(before.line)\n\(after.line)\n"
        try metrics.write(
            to: artifacts.appendingPathComponent("preview-metrics.txt"), atomically: true, encoding: .utf8
        )
    }

    private func captureMotion(
        _ preview: AudienceLocalPreview, mailbox: AudienceFrameMailbox, to directory: URL, stage: String
    ) throws -> PreviewMotion {
        var motion = PreviewMotion(stage: stage)
        let first = try nextFrame(preview, mailbox: mailbox, motion: &motion)
        try preview.save(first.bitmap, to: directory, named: "preview-\(stage)-1")
        let second = try nextFrame(preview, mailbox: mailbox, motion: &motion, differentFrom: first)
        try preview.save(second.bitmap, to: directory, named: "preview-\(stage)-2")
        return motion
    }

    private func nextFrame(
        _ preview: AudienceLocalPreview, mailbox: AudienceFrameMailbox,
        motion: inout PreviewMotion, differentFrom previous: PreviewFrame? = nil
    ) throws -> PreviewFrame {
        try XCTUnwrap(AudienceLocalPreview.wait(limit: 5) { () throws -> PreviewFrame? in
            guard let source = mailbox.latest(maxAge: PreviewMotion.freshness) else { return nil }
            CATransaction.flush()
            let bitmap = try preview.capture()
            let image = try XCTUnwrap(bitmap.cgImage)
            let backing = try PreviewPixels.sample(image, fittingIn: nil)
            try motion.observe(source, fittingIn: CGSize(width: image.width, height: image.height))
            guard let match = motion.match(backing, differentFrom: previous) else { return nil }
            motion.matchedBackingFrames += 1
            return PreviewFrame(bitmap: bitmap, backing: backing, source: match)
        }, "No fresh, \(previous == nil ? "visible" : "changing") external frame matched the Preview backing.")
    }
}

/// Real AppKit Preview fixture; reusable for rendering other scenes and compositor layers.
@MainActor
final class AudienceLocalPreview {
    let output: AudienceOutput
    let manager: AudienceManager
    private let currentWindow: () -> NSWindow

    var window: NSWindow {
        currentWindow()
    }

    init(
        playback: AudiencePlayback? = nil, now: @escaping () -> Date = Date.init,
        uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) throws {
        var shown: NSWindow?
        let output = AudienceOutput(orderWindow: { window in
            window.orderFrontRegardless()
            shown = window
        })
        let manager = AudienceManager(now: now, output: output, playback: playback, uptime: uptime)
        manager.armPreview()
        guard output.active, output.isPreview, let first = shown, first.isVisible else {
            manager.disarm()
            throw PreviewError.noWindow
        }
        self.output = output
        self.manager = manager
        currentWindow = { shown ?? first }
    }

    static func trustedEnvironment() throws -> (source: AudienceVisualSource, artifacts: URL) {
        let environment = ProcessInfo.processInfo.environment
        guard let directory = environment["RIG_LOCAL_PREVIEW"], !directory.isEmpty else {
            throw XCTSkip("Set RIG_LOCAL_PREVIEW to a private output directory to run the real Mac Preview check.")
        }
        let application = try XCTUnwrap(
            environment["RIG_SYPHON_APPLICATION"].flatMap { $0 == "ProjectMilkSyphon" ? $0 : nil },
            "Explicitly set RIG_SYPHON_APPLICATION=ProjectMilkSyphon and start a trusted animated sender first."
        )
        _ = NSApplication.shared
        let syphon = SyphonServerDirectory.shared()
        let identity = try XCTUnwrap(wait(limit: 5) { () throws -> String? in
            let matches = syphon.servers.filter { $0[SyphonServerDescriptionAppNameKey] as? String == application }
            guard !matches.isEmpty else { return nil }
            let entry = try XCTUnwrap(matches.count == 1 ? matches.first : nil, "The trusted sender is ambiguous.")
            let id = entry[SyphonServerDescriptionUUIDKey] as? String
            return try XCTUnwrap(id.flatMap { $0.isEmpty ? nil : $0 }, "The trusted entry has no identity.")
        }, "No trusted animated sender was advertised in the Syphon directory.")
        let artifacts = URL(fileURLWithPath: directory, isDirectory: true)
        try FileManager.default.createDirectory(at: artifacts, withIntermediateDirectories: true)
        return (.syphon(identity), artifacts)
    }

    func capture() throws -> NSBitmapImageRep {
        let view = try XCTUnwrap(window.contentView)
        view.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap
    }

    func captureBlack(to directory: URL, named name: String) throws {
        let bitmap = try capture()
        let image = try XCTUnwrap(bitmap.cgImage)
        let pixels = try PreviewPixels.read(image, width: image.width, height: image.height, fittingIn: nil)
        XCTAssertTrue(pixels.isOpaqueBlack, "The Preview backing must already be opaque black.")
        try save(bitmap, to: directory, named: name)
    }

    func save(_ bitmap: NSBitmapImageRep, to directory: URL, named name: String) throws {
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: directory.appendingPathComponent("\(name).png"), options: .atomic)
    }

    static func wait<Value>(limit: TimeInterval, until condition: () throws -> Value?) rethrows -> Value? {
        let deadline = ProcessInfo.processInfo.systemUptime + limit
        repeat {
            if let value = try condition() {
                return value
            }
            let remaining = deadline - ProcessInfo.processInfo.systemUptime
            if remaining <= 0 {
                break
            }
            // Service the window, Syphon announcements and mailbox wakes until the condition is true.
            RunLoop.current.run(mode: .default, before: Date.now.addingTimeInterval(min(remaining, 0.01)))
        } while ProcessInfo.processInfo.systemUptime < deadline
        return nil
    }
}

private enum PreviewError: Error {
    case noWindow
}

private struct PreviewFrame {
    let bitmap: NSBitmapImageRep
    let backing: PreviewPixels
    let source: PreviewPixels
}

private struct PreviewMotion {
    static let freshness: TimeInterval = 0.25

    let stage: String
    var matchedBackingFrames = 0
    private var freshMailboxFrames = 0
    private var lastSource: CGImage?
    private var recent: [(time: TimeInterval, pixels: PreviewPixels)] = []

    init(stage: String) {
        self.stage = stage
    }

    var line: String {
        "stage=\(stage) observed_fresh_mailbox_frames=\(freshMailboxFrames)"
            + " matched_backing_frames=\(matchedBackingFrames)"
    }

    mutating func observe(_ image: CGImage, fittingIn size: CGSize) throws {
        let now = ProcessInfo.processInfo.systemUptime
        recent.removeAll { now - $0.time > Self.freshness }
        guard image !== lastSource else { return }
        lastSource = image
        freshMailboxFrames += 1
        try recent.append((now, PreviewPixels.sample(image, fittingIn: size)))
    }

    func match(_ backing: PreviewPixels, differentFrom previous: PreviewFrame?) -> PreviewPixels? {
        guard !backing.isOpaqueBlack, previous.map({ backing.distance(to: $0.backing) >= 3 }) ?? true else {
            return nil
        }
        // SwiftUI can display a slightly older frame than the worker's latest slot. Match recent
        // input pixels against the actual backing; changing generated fallback is not proof.
        return recent.reversed().first { candidate in
            backing.distance(to: candidate.pixels) <= 8
                && (previous.map { candidate.pixels.distance(to: $0.source) >= 3 } ?? true)
        }?.pixels
    }
}

struct PreviewPixels {
    let rgba: [UInt8]

    var isOpaqueBlack: Bool {
        rgba.enumerated().allSatisfy { index, channel in
            index % 4 == 3 ? channel == 255 : channel <= 2
        }
    }

    static func sample(_ image: CGImage, fittingIn size: CGSize?) throws -> Self {
        try read(image, width: 48, height: 27, fittingIn: size)
    }

    static func read(_ image: CGImage, width: Int, height: Int, fittingIn size: CGSize?) throws -> Self {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        try rgba.withUnsafeMutableBytes { buffer in
            let alpha = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
            let order = CGBitmapInfo.byteOrder32Big.union(alpha)
            let context = try XCTUnwrap(CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: space, bitmapInfo: order.rawValue
            ))
            let bounds = CGRect(x: 0, y: 0, width: width, height: height)
            context.interpolationQuality = .high
            if let size {
                context.setFillColor(CGColor.black)
                context.fill(bounds)
                context.draw(image, in: fit(image, in: size, bounds: bounds))
            } else {
                context.draw(image, in: bounds)
            }
        }
        return Self(rgba: rgba)
    }

    func distance(to other: Self) -> Double {
        let delta = rgba.indices.reduce(0) { sum, index in
            sum + (index % 4 == 3 ? 0 : abs(Int(rgba[index]) - Int(other.rgba[index])))
        }
        return Double(delta) / Double(rgba.count / 4 * 3)
    }

    private static func fit(_ image: CGImage, in size: CGSize, bounds: CGRect) -> CGRect {
        let scale = min(size.width / CGFloat(image.width), size.height / CGFloat(image.height))
        let width = CGFloat(image.width) * scale * bounds.width / size.width
        let height = CGFloat(image.height) * scale * bounds.height / size.height
        return CGRect(
            x: (bounds.width - width) / 2, y: (bounds.height - height) / 2, width: width, height: height
        )
    }
}
