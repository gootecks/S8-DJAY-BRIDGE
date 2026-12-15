import DjayLibrary
import Foundation
import S8Views

/// Saved markers are library evidence, not OSC events or waveform proof. The session samples this
/// cache without waiting for a copy of the database, even when djay is writing the WAL.
@MainActor
final class RigSavedCues {
    typealias Loader = @Sendable (URL, Set<String>) throws -> [String: DjaySavedCues]

    private struct Revision: Equatable, Sendable {
        let database: FileRevision
        let journal: FileRevision?

        init?(_ url: URL) {
            guard let database = FileRevision(url: url) else { return nil }
            self.database = database
            journal = FileRevision(url: URL(fileURLWithPath: url.path + "-wal"))
        }
    }

    private struct Track: Sendable {
        let duration: Double
        let cues: [DeckSnapshot.Cue]
        let latestCueTime: Double

        init(_ saved: DjaySavedCues) {
            duration = saved.duration
            // An uncoloured marker has no saved RGB, even if djay resolves a number or section colour.
            cues = saved.points.map { DeckSnapshot.Cue(time: $0.time, name: $0.name, color: $0.storedColorHex) }
            latestCueTime = saved.points.lazy.map(\.time).max() ?? 0
        }
    }

    private let url: URL
    private let load: Loader
    private var active: [Int: RigReadout.ResolvedLoad] = [:]
    private var tracks: [Int: Track] = [:]
    private var revision: Revision?
    private var nextCheck: TimeInterval = 0
    private var pending: Task<Void, Never>?

    init(
        url: URL = DjayLibrarySnapshot.defaultDatabaseURL,
        load: @escaping Loader = { try DjaySavedCues.load(databaseURL: $0, trackIDs: $1) }
    ) {
        self.url = url
        self.load = load
    }

    func reset() {
        pending?.cancel()
        active.removeAll()
        tracks.removeAll()
        revision = nil
        nextCheck = 0
    }

    func observe(_ readout: RigReadout, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        for deck in 1 ... 4 {
            let current = readout.resolvedLoad(for: deck)
            guard current != active[deck] else { continue }
            active[deck] = current
            tracks[deck] = nil
            // A result for an earlier load cannot repopulate this deck, even after a rapid A → B → A.
            pending?.cancel()
            revision = nil
            nextCheck = 0
        }
        guard !active.isEmpty, pending == nil, now >= nextCheck else { return }
        nextCheck = now + 2
        pending = Task(priority: .utility) { [weak self, url, load, active, revision] in
            let result = await Self.refresh(url: url, loads: active, previous: revision, load: load)
            guard let self else { return }
            pending = nil
            guard !Task.isCancelled, let result else { return }
            self.revision = result.revision
            tracks = active.compactMapValues { result.tracks[$0.track] }
        }
    }

    func points(for deck: Int, duration: Double?) -> [DeckSnapshot.Cue] {
        // The resolved library ID already establishes identity; duration is a separate sanity check.
        guard let track = tracks[deck], let duration, duration.isFinite, duration > 0,
              track.duration.isFinite, track.duration > 0,
              abs(track.duration - duration) <= min(0.1, duration * 0.01) else { return [] }
        guard track.latestCueTime > duration else { return track.cues }
        return track.cues.filter { $0.time <= duration }
    }

    private nonisolated static func refresh(
        url: URL, loads: [Int: RigReadout.ResolvedLoad], previous: Revision?, load: Loader
    ) async -> (revision: Revision?, tracks: [String: Track])? {
        guard let current = Revision(url) else { return (nil, [:]) }
        guard current != previous, !Task.isCancelled else { return nil }
        let ids = Set(loads.values.map(\.track))
        guard let saved = try? load(url, ids), current == Revision(url) else { return (nil, [:]) }
        return (current, saved.mapValues(Track.init))
    }

    func settle() async {
        await pending?.value
    }
}
