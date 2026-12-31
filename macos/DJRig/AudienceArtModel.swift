import CoreGraphics
import Foundation

/// Drives the off-main engine for one canvas. Keep the last picture during countdown
/// ticks and safe gain changes, but never hold revoked or replaced content.
@MainActor
final class AudienceArtModel: ObservableObject {
    static let frameMaxAge: TimeInterval = 1
    static let animationInterval: TimeInterval = 1.0 / 12

    @Published private(set) var image: CGImage?

    private enum Transition {
        case clear
        case countdown
        case gain
        case withdraw(Set<Int>)
    }

    private var withheldDecks: Set<Int> = []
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
        let transition = changed && !resized ? Self.transition(from: self.scene, to: scene) : .clear
        self.scene = scene
        pixels = size
        self.frames = frames
        if changed {
            if timer == nil {
                started = Date()
            }
            apply(transition)
        }
        schedule()
        guard changed else { return }
        render()
    }

    private func apply(_ transition: Transition) {
        // In-flight gain-only frames remain eligible, even during a fast fader sweep.
        if case .gain = transition {
            return
        }
        barrier = (engine?.latestSequence ?? 0) + 1
        switch transition {
        case .clear:
            withheldDecks.removeAll()
            image = nil
        case let .withdraw(decks):
            objectWillChange.send()
            withheldDecks.formUnion(decks)
        case .countdown, .gain:
            break
        }
    }

    /// Keep the canvas for gain changes and partial withdrawals: it can mask individual deck slots.
    /// If no authorized layer survives, remove the old canvas before the next SwiftUI update.
    static func needsBlackout(from previous: PublicScene, to next: PublicScene) -> Bool {
        guard case .nowPlaying(.some) = previous, next != .blackout,
              case .clear = transition(from: previous, to: next) else { return false }
        return true
    }

    private static func transition(from previous: PublicScene, to next: PublicScene) -> Transition {
        switch (previous, next) {
        case (.countdown, .countdown):
            return .countdown
        case let (.nowPlaying(old?), .nowPlaying(new?)):
            let before = old.visibleLayers
            let after = new.visibleLayers
            let withdrawn = before.filter { layer in
                !after.contains { layer.matchesContent(of: $0) }
            }
            if withdrawn.isEmpty {
                return .gain
            }
            let decks = Set(withdrawn.compactMap(\.deck))
            // Only retain a composite when every withdrawn layer occupied its own deck slot.
            return decks.count == withdrawn.count && withdrawn.count < before.count ? .withdraw(decks) : .clear
        default:
            return .clear
        }
    }

    /// Select a safe picture even before SwiftUI's scene-change callback reaches the model.
    func picture(for next: PublicScene) -> (image: CGImage, withheldDecks: Set<Int>)? {
        guard let image else { return nil }
        if scene == next {
            return (image, withheldDecks)
        }
        switch Self.transition(from: scene, to: next) {
        case .clear: return nil
        case let .withdraw(decks): return (image, withheldDecks.union(decks))
        case .countdown, .gain: return (image, withheldDecks)
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        barrier = (engine?.latestSequence ?? 0) + 1
        image = nil
        withheldDecks.removeAll()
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
        barrier = sequence + 1
        image = picture
        withheldDecks.removeAll()
    }
}
