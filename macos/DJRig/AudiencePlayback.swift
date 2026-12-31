import CoreGraphics
import Foundation

/// One private lookup per continuous on-air load. Completion only stages pixels; the audience
/// clock rechecks freshness and permission before sending anything to the presenter.
@MainActor
final class AudiencePlayback {
    typealias Loader = @Sendable (String) async -> CGImage?

    private let load: Loader
    private var selection: AudienceFeed.Selection?
    private var artwork: CGImage?
    private(set) var pending: Task<Void, Never>?

    init(load: @escaping Loader = { await AudienceCover.load(trackID: $0) }) {
        self.load = load
    }

    /// Refresh the deadline even when the visible fields have not changed.
    @discardableResult
    func update(_ next: AudienceFeed.Selection?) -> Bool {
        let previous = selection
        selection = next
        guard previous?.recording != next?.recording else { return previous?.track != next?.track }
        pending?.cancel()
        pending = nil
        artwork = nil
        if let recording = next?.recording {
            pending = Task(priority: .utility) { [weak self, load] in
                let image = await load(recording.load.track)
                // Cancellation also fences a rapid A → B → A with the very same load identity.
                guard !Task.isCancelled else { return }
                self?.artwork = image
                self?.pending = nil
            }
        }
        return true
    }

    func current(sharing: Bool, at uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> PublicTrack? {
        guard let selection else { return nil }
        guard uptime < selection.expiresAt else {
            update(nil)
            return nil
        }
        if sharing, var track = selection.track {
            track.artwork = artwork
            return track
        }
        return artwork.map { PublicTrack(title: "", artist: "", artwork: $0) }
    }
}
