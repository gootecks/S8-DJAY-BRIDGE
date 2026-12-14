import CoreGraphics
import Foundation

/// Drives the off-main engine for one canvas. `image` is nil (black) until a frame for the *current*
/// scene and size arrives; a late frame from an older scene, or a failed render, never reaches the screen.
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
        let changed = scene != self.scene || size?.width != pixels?.width || size?.height != pixels?.height
        self.scene = scene
        pixels = size
        self.frames = frames
        if changed {
            if timer == nil {
                started = Date()
            }
            // Anything already in flight belongs to the previous scene or size.
            barrier = (engine?.latestSequence ?? 0) + 1
            image = nil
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
