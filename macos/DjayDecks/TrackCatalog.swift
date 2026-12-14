import DjayLibrary
import Foundation
import S8Views

public struct CatalogEntry {
    public let trackID: String
    public let duration: Double?
    public let cues: [DjayCuePoint]
    public let analysis: TrackAnalysis?
    public let analysisSource: DeckSnapshot.AnalysisSource?

    public init(
        trackID: String, duration: Double? = nil, cues: [DjayCuePoint] = [], analysis: TrackAnalysis? = nil,
        analysisSource: DeckSnapshot.AnalysisSource? = nil
    ) {
        self.trackID = trackID
        self.duration = duration
        self.cues = cues
        self.analysis = analysis
        self.analysisSource = analysisSource
    }
}

public protocol TrackCatalog {
    func entry(title: String, artist: String?, length: TrackLengthHint?) -> CatalogEntry?
}

public struct AnalysisStore {
    public static var defaultLegacyRoot: URL {
        let support = "Library/Group Containers/VJXTL73S8G.com.algoriddim.userdata/Library/Application Support"
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("\(support)/Algoriddim/Metadata")
    }

    public static var defaultCurrentRoot: URL {
        let container = "Library/Containers/com.algoriddim.djay-iphone-free/Data/Library/Application Support"
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("\(container)/djay Pro/Metadata")
    }

    private let legacyRoot: URL
    private let currentRoot: URL

    public init(
        legacyRoot: URL = AnalysisStore.defaultLegacyRoot, currentRoot: URL = AnalysisStore.defaultCurrentRoot
    ) {
        self.legacyRoot = legacyRoot
        self.currentRoot = currentRoot
    }

    fileprivate enum Contents {
        case plist(TrackAnalysis)
        case djmd
        case unreadable
    }

    fileprivate struct FileVersion: Equatable {
        let url: URL
        let modified: Date?
        let size: UInt64?
        let inode: UInt64?

        init?(_ url: URL) {
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
                  attributes[.type] as? FileAttributeType == .typeRegular else { return nil }
            self.url = url
            modified = attributes[.modificationDate] as? Date
            size = (attributes[.size] as? NSNumber)?.uint64Value
            inode = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value
        }

        func read() -> Contents {
            do {
                return try .plist(TrackAnalysis.load(url: url))
            } catch AnalysisError.unsupportedDJMD {
                return .djmd
            } catch {
                return .unreadable
            }
        }
    }

    fileprivate struct File {
        let version: FileVersion
        let contents: Contents
    }

    fileprivate struct Lookup {
        let current: File?
        let legacy: File?
        let analysis: TrackAnalysis?
        let source: DeckSnapshot.AnalysisSource
    }

    private func version(of name: String, in root: URL, cached: FileVersion?) -> FileVersion? {
        let direct = root.appendingPathComponent(name)
        if let file = FileVersion(direct) {
            return file
        }
        if let cached, cached.url != direct, let file = FileVersion(cached.url) {
            return file
        }
        let manager = FileManager.default
        guard let shards = try? manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else {
            return nil
        }
        for shard in shards {
            if let file = FileVersion(shard.appendingPathComponent(name)) {
                return file
            }
        }
        return nil
    }

    private func file(named name: String, in root: URL, cached: File?) -> File? {
        guard let version = version(of: name, in: root, cached: cached?.version) else { return nil }
        if let cached, cached.version == version {
            return cached
        }
        return File(version: version, contents: version.read())
    }

    fileprivate func lookup(for trackID: String, cached: Lookup?) -> Lookup {
        let name = trackID + ".djayMetadata"
        let current = file(named: name, in: currentRoot, cached: cached?.current)
        if case let .plist(analysis)? = current?.contents {
            return Lookup(current: current, legacy: nil, analysis: analysis, source: .current)
        }

        let legacy = file(named: name, in: legacyRoot, cached: cached?.legacy)
        if case let .plist(analysis)? = legacy?.contents {
            let source: DeckSnapshot.AnalysisSource = current == nil ? .legacy : .staleLegacy
            return Lookup(current: current, legacy: legacy, analysis: analysis, source: source)
        }

        let source: DeckSnapshot.AnalysisSource = switch (current?.contents, legacy?.contents) {
        case (.djmd?, _), (_, .djmd?): .unsupportedV6
        default: .missing
        }
        return Lookup(current: current, legacy: legacy, analysis: nil, source: source)
    }
}

struct DatabaseSignature: Equatable {
    struct File: Equatable {
        let modified: Date?
        let size: Int?
    }

    let database: File
    let journal: File

    init(databaseURL: URL) {
        database = Self.stat(databaseURL)
        journal = Self.stat(URL(fileURLWithPath: databaseURL.path + "-wal"))
    }

    private static func stat(_ url: URL) -> File {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return File(
            modified: attributes?[.modificationDate] as? Date, size: (attributes?[.size] as? NSNumber)?.intValue
        )
    }
}

public final class LibraryCatalog: TrackCatalog {
    public typealias Loader = (URL) throws -> DjayLibrarySnapshot

    private let databaseURL: URL
    private let store: AnalysisStore
    private let checkInterval: TimeInterval
    private let loader: Loader
    private let now: () -> Date
    private let didReload: (Bool) -> Void
    private let queue = DispatchQueue(label: "LibraryCatalog.reload")
    private let lock = NSLock()
    private var snapshot: DjayLibrarySnapshot?
    private var loadedSignature: DatabaseSignature?
    private var lastCheck: Date?
    private var reloading = false
    private var analyses: [String: AnalysisStore.Lookup] = [:]

    public init(
        databaseURL: URL = DjayLibrarySnapshot.defaultDatabaseURL, store: AnalysisStore = AnalysisStore(),
        checkInterval: TimeInterval = 5, now: @escaping () -> Date = Date.init,
        loader: @escaping Loader = { try DjayLibrarySnapshot.load(databaseURL: $0) },
        didReload: @escaping (Bool) -> Void = { _ in }
    ) {
        self.databaseURL = databaseURL
        self.store = store
        self.checkInterval = checkInterval
        self.now = now
        self.loader = loader
        self.didReload = didReload
    }

    public func entry(title: String, artist: String?, length: TrackLengthHint?) -> CatalogEntry? {
        let current = currentSnapshot()
        guard let current, let matches = candidates(in: current, title: title, artist: artist, length: length),
              let first = matches.first else { return nil }
        var track = first
        var selected = analysis(for: first.id)
        if selected.analysis == nil {
            for match in matches.dropFirst() {
                let candidate = analysis(for: match.id)
                if candidate.analysis != nil || (selected.source == .missing && candidate.source == .unsupportedV6) {
                    (track, selected) = (match, candidate)
                }
                if selected.analysis != nil {
                    break
                }
            }
        }
        return CatalogEntry(
            trackID: track.id, duration: track.duration, cues: current.cuePoints(trackID: track.id),
            analysis: selected.analysis, analysisSource: selected.source
        )
    }

    private func candidates(
        in snapshot: DjayLibrarySnapshot, title: String, artist: String?, length: TrackLengthHint?
    ) -> [DjayTrack]? {
        let matches = snapshot.tracks(title: title, artist: artist)
        var tracks = matches.tracks
        if let length {
            let fitting = tracks.filter { $0.duration.map(length.admits) ?? true }
            if !fitting.isEmpty {
                tracks = fitting
            } else if !matches.artistMatched {
                return nil
            }
        }
        if !matches.artistMatched {
            let durations = tracks.compactMap(\.duration)
            let spread = (durations.max() ?? 0) - (durations.min() ?? 0)
            if spread > TrackLengthHint.tolerance {
                return nil
            }
        }
        return tracks.isEmpty ? nil : tracks
    }

    private func analysis(for id: String) -> AnalysisStore.Lookup {
        lock.lock()
        let cached = analyses[id]
        lock.unlock()
        let lookup = store.lookup(for: id, cached: cached)
        lock.lock()
        analyses[id] = lookup.source == .missing ? nil : lookup
        lock.unlock()
        return lookup
    }

    private func currentSnapshot() -> DjayLibrarySnapshot? {
        let time = now()
        lock.lock()
        let first = lastCheck == nil
        if first || (!reloading && time.timeIntervalSince(lastCheck ?? time) >= checkInterval) {
            lastCheck = time
            let signature = DatabaseSignature(databaseURL: databaseURL)
            if first || signature != loadedSignature {
                reloading = true
                lock.unlock()
                if first {
                    queue.sync { reload(signature) }
                } else {
                    queue.async { self.reload(signature) }
                }
                lock.lock()
            }
        }
        defer { lock.unlock() }
        return snapshot
    }

    private func reload(_ signature: DatabaseSignature) {
        let loaded = try? loader(databaseURL)
        lock.lock()
        if let loaded {
            snapshot = loaded
            loadedSignature = signature
        }
        reloading = false
        lock.unlock()
        didReload(loaded != nil)
    }
}
