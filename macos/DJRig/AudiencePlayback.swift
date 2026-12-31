import CoreGraphics
import Foundation

/// One private lookup per continuous on-air load. Completion only stages pixels; the audience
/// clock rechecks freshness and permission before sending anything to the presenter.
@MainActor
final class AudiencePlayback {
    typealias Loader = @Sendable (String) async -> CGImage?

    private struct Cover {
        var pending: Task<Void, Never>?
        var artwork: CGImage?
    }

    private let load: Loader
    private var layers: [AudienceFeed.Layer] = []
    private var covers: [Int: Cover] = [:]

    init(load: @escaping Loader = { await AudienceCover.load(trackID: $0) }) {
        self.load = load
    }

    /// Refresh the deadline even when the visible fields have not changed.
    @discardableResult
    func update(_ next: AudienceFeed.Selection?) -> Bool {
        let previous = layers
        layers = next?.layers ?? []
        let checkedAt = next?.checkedAt ?? .infinity
        var removedCover = false
        for layer in previous {
            guard let recording = layer.recording else { continue }
            if checkedAt >= layer.expiresAt || !layers.contains(where: { $0.recording == recording }) {
                removeCover(for: recording.deck)
                removedCover = true
            }
        }
        for layer in layers {
            guard let recording = layer.recording, covers[recording.deck] == nil else { continue }
            let task = Task(priority: .utility) { [weak self, load] in
                let image = await load(recording.load.track)
                // Cancellation also fences a rapid A → B → A with the very same load identity.
                guard !Task.isCancelled else { return }
                self?.covers[recording.deck]?.artwork = image
                self?.covers[recording.deck]?.pending = nil
            }
            covers[recording.deck] = Cover(pending: task)
        }
        if removedCover {
            return true
        }
        return !previous.elementsEqual(layers) {
            $0.recording == $1.recording && $0.track == $1.track
        }
    }

    func pending(for deck: Int) -> Task<Void, Never>? {
        covers[deck]?.pending
    }

    func current(sharing: Bool, at uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> PublicTrack? {
        for layer in layers where uptime >= layer.expiresAt {
            if let recording = layer.recording {
                removeCover(for: recording.deck)
            }
        }
        layers.removeAll { uptime >= $0.expiresAt }
        var first: PublicTrack?
        for layer in layers {
            var track = layer.track
            if let recording = layer.recording {
                track.artwork = covers[recording.deck]?.artwork
            }
            if !sharing {
                guard let artworkOnly = track.artworkOnly else { continue }
                track = artworkOnly
            }
            guard !track.title.isEmpty || !track.artist.isEmpty || track.artwork != nil else { continue }
            if first == nil {
                first = track
            } else {
                first?.companions.append(track)
            }
        }
        return first
    }

    private func removeCover(for deck: Int) {
        covers.removeValue(forKey: deck)?.pending?.cancel()
    }
}
