import Darwin
import Foundation
import S8Views

struct RigNextUpReference: Equatable {
    let deck: Int
    let load: RigReadout.ResolvedLoad

    /// One confirmed playing deck, regardless of which panel or deck is being browsed.
    static func playing(in readout: RigReadout) -> RigNextUpReference? {
        var playing: Int?
        for deck in 1 ... 4 where readout.freshReading(deck)?.observedPlaying == true {
            guard playing == nil else { return nil }
            playing = deck
        }
        guard let deck = playing, let load = readout.resolvedLoad(for: deck) else { return nil }
        return RigNextUpReference(deck: deck, load: load)
    }

    var heading: String {
        "Next Up · From Deck \(["A", "B", "C", "D"][deck - 1])"
    }
}

struct RigNextUpCandidate: Decodable, Equatable, Sendable {
    enum Availability: String, Decodable, Sendable {
        case available, unavailable, unknown
    }

    let trackID: String
    let title: String
    let artist: String?
    let source: String
    let availability: Availability
    let playedAfter: Int?
    let similarity: Double?
    let keyStep: Int?
    let introBars: Int?
    let played: Bool?

    private enum CodingKeys: String, CodingKey {
        case trackID = "track_id"
        case playedAfter = "played_after"
        case keyStep = "key_step"
        case introBars = "intro_bars"
        case title, artist, source, availability, similarity, played
    }

    var isValid: Bool {
        !trackID.allSatisfy(\.isWhitespace) && !title.allSatisfy(\.isWhitespace) && !source.allSatisfy(\.isWhitespace)
            && (playedAfter.map { $0 > 0 } ?? true) && (introBars.map { $0 > 0 } ?? true)
            && (similarity.map { (0 ... 1).contains($0) } ?? true)
            && (keyStep.map { (-5 ... 5).contains($0) } ?? true)
    }

    func rendered(loaded: Bool) -> RigListRow {
        // Identify otherwise identical cuts before longer evidence can be clipped on the panel.
        var notes = [source]
        if loaded {
            notes.append("Loaded")
        }
        if played == true {
            notes.append("Played")
        }
        switch availability {
        case .available: break
        case .unavailable: notes.append("Unavailable")
        case .unknown: notes.append("Availability unknown")
        }
        if let playedAfter {
            notes.append("After ×\(playedAfter)")
        }
        if let similarity {
            notes.append("Sound \(Int((similarity * 100).rounded()))%")
        }
        if let keyStep {
            notes.append("Key \(keyStep == 0 ? "same" : (keyStep > 0 ? "+\(keyStep)" : "−\(-keyStep)"))")
        }
        if let introBars {
            notes.append("Intro \(introBars) bars")
        }
        if let artist, !artist.isEmpty {
            notes.append(artist)
        }
        return RigListRow(id: trackID, title: title, subtitle: notes.joined(separator: " · "))
    }
}

struct RigNextUpPresentation: Equatable {
    let reference: RigNextUpReference?
    var rows: [RigNextUpCandidate] = []
    var loaded: Set<String> = []
    let message: String
}

/// Shared sidecar read and refresh; the two browsers own their cursors independently.
/// Only one read is in flight, and its result cannot cross a reference or visibility change.
@MainActor
final class RigNextUp {
    typealias Loader = @Sendable (RigNextUpFile.Version?) async -> RigNextUpFile.Read
    private let loader: Loader
    private let interval: TimeInterval
    private var reference: RigNextUpReference?
    private var generation: UInt64 = 0
    private var nextRead: TimeInterval = 0
    private var task: Task<Void, Never>?
    private var cached: RigNextUpFile.Read = .unavailable
    private var checked = false
    var didRead: (() -> Void)?

    convenience init(url: URL = RigNextUpFile.defaultURL, interval: TimeInterval = 2) {
        self.init(interval: interval) { version in
            await Task.detached(priority: .utility) { RigNextUpFile.read(url, unchangedSince: version) }.value
        }
    }

    init(interval: TimeInterval = 2, loader: @escaping Loader) {
        self.interval = interval
        self.loader = loader
    }

    var stagedAnnouncements: [Int: String] = [:]

    func musicReference(in readout: RigReadout) -> RigNextUpReference? {
        guard let playing = RigNextUpReference.playing(in: readout) else { return nil }
        guard stagedAnnouncements[playing.deck] == playing.load.track else { return playing }
        // A spoken interlude may pause the music, but never carry a reference across a reload.
        guard let reference, reference.deck <= 2, readout.resolvedLoad(for: reference.deck) == reference.load
        else { return nil }
        return reference
    }

    @discardableResult
    func update(reference: RigNextUpReference?) -> Bool {
        let changed = self.reference != reference
        if changed {
            self.reference = reference
            generation &+= 1
            nextRead = 0
            checked = false
        }
        startIfNeeded()
        return changed
    }

    func presentation(loaded: Set<String>) -> RigNextUpPresentation {
        guard let reference else {
            return RigNextUpPresentation(reference: nil, message: "Play one fresh, identified track for Next Up")
        }
        guard checked else {
            return RigNextUpPresentation(reference: reference, message: "Checking djaykit candidates…")
        }
        switch cached {
        case let .snapshot(_, references):
            let rows = references[reference.load.track] ?? []
            let message = rows.isEmpty ? "No djaykit candidates for this track" : "Offline djaykit · Browse only"
            return RigNextUpPresentation(reference: reference, rows: rows, loaded: loaded, message: message)
        case .invalid:
            return RigNextUpPresentation(reference: reference, message: "Invalid djaykit candidates")
        case .unavailable, .unchanged:
            return RigNextUpPresentation(
                reference: reference, message: "Recommendations unavailable · no djaykit candidates"
            )
        }
    }

    /// Awaits the single read and any replacement triggered by a changed reference. Test-only synchronization.
    func settle() async {
        while let task {
            await task.value
        }
    }

    private func startIfNeeded() {
        guard reference != nil, task == nil, ProcessInfo.processInfo.systemUptime >= nextRead else { return }
        let requested = generation
        let loader = loader
        let version = cached.version
        task = Task { [weak self] in
            let read = await loader(version)
            self?.finish(read, generation: requested)
        }
    }

    private func finish(_ read: RigNextUpFile.Read, generation requested: UInt64) {
        task = nil
        guard generation == requested else {
            startIfNeeded()
            return
        }
        nextRead = ProcessInfo.processInfo.systemUptime + interval
        switch read {
        case .unchanged:
            if checked {
                return
            }
        default:
            cached = read
        }
        checked = true
        didRead?()
    }
}

enum RigNextUpFile {
    static let defaultURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/DJRig/next-up.json")
    private static let maxBytes = 4 * 1024 * 1024

    struct Version: Equatable, Sendable {
        private let device: dev_t
        private let inode: ino_t
        private let size: off_t
        private let modifiedSeconds: time_t
        private let modifiedNanos: Int
        private let changedSeconds: time_t
        private let changedNanos: Int

        init(_ metadata: stat) {
            device = metadata.st_dev
            inode = metadata.st_ino
            size = metadata.st_size
            modifiedSeconds = metadata.st_mtimespec.tv_sec
            modifiedNanos = metadata.st_mtimespec.tv_nsec
            changedSeconds = metadata.st_ctimespec.tv_sec
            changedNanos = metadata.st_ctimespec.tv_nsec
        }
    }

    enum Read: Sendable {
        case unavailable, invalid, unchanged
        case snapshot(Version, [String: [RigNextUpCandidate]])

        var version: Version? {
            if case let .snapshot(version, _) = self {
                return version
            }
            return nil
        }
    }

    static func read(_ url: URL, unchangedSince previous: Version?) -> Read {
        let descriptor = url.withUnsafeFileSystemRepresentation { path in
            path.map { open($0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC) } ?? -1
        }
        guard descriptor >= 0 else { return .unavailable }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0, metadata.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
              metadata.st_size > 0, metadata.st_size <= maxBytes
        else { return .invalid }
        let version = Version(metadata)
        if version == previous {
            return .unchanged
        }
        let count = Int(metadata.st_size)
        guard let data = try? handle.read(upToCount: count + 1), data.count == count,
              fstat(descriptor, &metadata) == 0, Version(metadata) == version,
              let document = try? JSONDecoder().decode(RigNextUpDocument.self, from: data),
              let references = document.indexed()
        else { return .invalid }
        return .snapshot(version, references)
    }
}

private struct RigNextUpDocument: Decodable {
    let schema: String
    let revision: String
    let references: [RigNextUpDocumentReference]

    func indexed() -> [String: [RigNextUpCandidate]]? {
        guard schema == "next-up/1", !revision.allSatisfy(\.isWhitespace), references.count <= 100 else { return nil }
        var indexed: [String: [RigNextUpCandidate]] = [:]
        for reference in references {
            let trackID = reference.trackID
            guard !trackID.allSatisfy(\.isWhitespace), indexed[trackID] == nil, reference.rows.count <= 50 else {
                return nil
            }
            var seen: Set<String> = [trackID]
            for row in reference.rows {
                guard row.isValid, seen.insert(row.trackID).inserted else { return nil }
            }
            indexed[trackID] = reference.rows
        }
        return indexed
    }
}

private struct RigNextUpDocumentReference: Decodable {
    let trackID: String
    let rows: [RigNextUpCandidate]

    private enum CodingKeys: String, CodingKey {
        case trackID = "track_id"
        case rows
    }
}
