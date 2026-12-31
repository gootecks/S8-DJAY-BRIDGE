import CoreGraphics
import Foundation

/// Drives the off-main engine for one canvas. Keep the last picture during countdown
/// ticks and safe gain changes, but never hold revoked or replaced content.
@MainActor
final class AudienceArtModel: ObservableObject {
    static let frameMaxAge: TimeInterval = 1
    static let animationInterval: TimeInterval = 1.0 / 12

    @Published private(set) var image: CGImage?

    struct Picture {
        let image: CGImage
        let withheldDecks: Set<Int>
        var externalFrames: AudienceFrameMailbox?
    }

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
    private var showingExternal = false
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
        let activeFrames = scene == .visual && size != nil ? frames : nil
        let feedChanged = activeFrames !== self.frames
        let previous = self.scene
        let sceneChanged = scene != previous
        let changed = feedChanged || sceneChanged || resized
        self.scene = scene
        pixels = size
        setFrames(activeFrames)
        if changed {
            if timer == nil {
                started = Date()
            }
            // The source image is independent of the generated-art raster size.
            if !showingExternal || sceneChanged || feedChanged {
                apply(feedChanged || resized ? .clear : Self.transition(from: previous, to: scene))
            }
        }
        schedule()
        guard changed else { return }
        refreshPicture()
    }

    private func setFrames(_ next: AudienceFrameMailbox?) {
        guard next !== frames else { return }
        let id = ObjectIdentifier(self)
        frames?.removeObserver(id)
        frames = next
        next?.observe(id) { [weak self] in
            self?.refreshPicture(renderFallback: false)
        }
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
            showingExternal = false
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
    func picture(for next: PublicScene) -> Picture? {
        guard let image else { return nil }
        if scene == next {
            return Picture(image: image, withheldDecks: withheldDecks, externalFrames: showingExternal ? frames : nil)
        }
        switch Self.transition(from: scene, to: next) {
        case .clear: return nil
        case let .withdraw(decks): return Picture(image: image, withheldDecks: withheldDecks.union(decks))
        case .countdown, .gain: return Picture(image: image, withheldDecks: withheldDecks)
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        setFrames(nil)
        apply(.clear)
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
                guard self.timer === tick else { return }
                self.refreshPicture()
            }
        }
    }

    private func refreshPicture(renderFallback: Bool = true) {
        if publishExternal() {
            return
        }
        let fellBack = showingExternal
        if fellBack {
            showingExternal = false
            image = nil
            frames?.metrics?.fallback()
        }
        guard renderFallback || fellBack, let pixels, scene != .blackout else { return }
        engine?.submit(AudienceArtRequest(
            scene: scene,
            width: pixels.width,
            height: pixels.height,
            phase: Date().timeIntervalSince(started),
            frame: nil
        ))
    }

    private func publishExternal() -> Bool {
        guard let frames, let latest = frames.latest(maxAge: Self.frameMaxAge) else { return false }
        guard !showingExternal || image !== latest else { return true }
        if !showingExternal {
            // An in-flight generated frame must not overwrite the live feed.
            barrier = (engine?.latestSequence ?? 0) + 1
            showingExternal = true
        }
        image = latest
        frames.metrics?.published()
        return true
    }

    func accept(_ sequence: UInt64, _ picture: CGImage?) {
        guard sequence >= barrier, scene != .blackout, !publishExternal() else { return }
        barrier = sequence + 1
        image = picture
        withheldDecks.removeAll()
    }
}
