import CoreGraphics
import Foundation

/// Drives the off-main engine for one canvas. Only countdown ticks keep the last
/// picture while rendering. Scene changes, resizing and render failures go black.
@MainActor
final class AudienceArtModel: ObservableObject {
    static let frameMaxAge: TimeInterval = 1
    static let animationInterval: TimeInterval = 1.0 / 12

    @Published private(set) var image: CGImage?

    private var engine: AudienceArtEngine?
    private var barrier: UInt64 = 0
    private var scene = PublicScene.blackout
    private var pixels: (width: Int, height: Int)?
    private var frames: AudienceFrameMailbox?
    private var timer: Timer?
    private var started = Date()

    init(renderer: @escaping AudienceArtEngine.Renderer = { AudienceArtRenderer.render($0) }) {
        engine = AudienceArtEngine(renderer: renderer) { [weak self] sequence, picture in
            Task { @MainActor in self?.accept(sequence, picture) }
        }
    }

    func update(scene: PublicScene, points: CGSize, scale: CGFloat, frames: AudienceFrameMailbox?) {
        let size = AudienceArtRequest.pixelSize(points: points, scale: scale)
        let resized = size?.width != pixels?.width || size?.height != pixels?.height
        let changed = scene != self.scene || resized
        let keepPicture = switch (self.scene, scene) {
        case (.countdown, .countdown): !resized
        default: false
        }
        self.scene = scene
        pixels = size
        self.frames = frames
        if changed {
            if timer == nil {
                started = Date()
            }
            // Even when holding a displayed countdown, reject any older tick still rendering.
            barrier = (engine?.latestSequence ?? 0) + 1
            if !keepPicture {
                image = nil
            }
        }
        schedule()
        guard changed else { return }
        render()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        barrier = (engine?.latestSequence ?? 0) + 1
        image = nil
        scene = .blackout
        pixels = nil
    }

    private var animated: Bool {
        switch scene {
        case .visual, .celebration: true
        case .blackout, .nowPlaying, .countdown: false
        }
    }

    private func schedule() {
        guard animated, pixels != nil else {
            timer?.invalidate()
            timer = nil
            return
        }
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: Self.animationInterval, repeats: true) { [weak self] tick in
            Task { @MainActor in
                guard let self else {
                    tick.invalidate()
                    return
                }
                self.render()
            }
        }
    }

    private func render() {
        guard let pixels, scene != .blackout, let engine else {
            image = nil
            return
        }
        let frame: CGImage? = if case .visual = scene {
            frames?.latest(maxAge: Self.frameMaxAge)
        } else {
            nil
        }
        engine.submit(AudienceArtRequest(
            scene: scene,
            width: pixels.width,
            height: pixels.height,
            phase: Date().timeIntervalSince(started),
            frame: frame
        ))
    }

    func accept(_ sequence: UInt64, _ picture: CGImage?) {
        guard sequence >= barrier, scene != .blackout else { return }
        image = picture
    }
}
