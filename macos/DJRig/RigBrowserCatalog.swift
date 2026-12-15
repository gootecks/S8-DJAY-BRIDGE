import DjayLibrary
import Foundation

/// A library track reduced to the values the browser shows, sorts and searches.
struct BrowserTrack: Equatable, Sendable {
    let id: String
    let title: String
    let artist: String
    let album: String
    let genre: String
    let bpm: Double?
    let key: String?
    let duration: TimeInterval?
    let added: Date?
    let localRecording: URL?
    /// Folded title, artist, album and genre, computed once so a keystroke never re-folds the library.
    let haystack: String

    init(
        id: String, title: String?, artist: String? = nil, album: String? = nil, genre: String? = nil,
        bpm: Double? = nil, key: String? = nil, duration: TimeInterval? = nil, added: Date? = nil,
        localRecording: URL? = nil
    ) {
        func clean(_ text: String?) -> String {
            text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        self.id = id
        self.title = clean(title).isEmpty ? "Untitled" : clean(title)
        self.artist = clean(artist)
        self.album = clean(album)
        self.genre = clean(genre)
        self.bpm = bpm.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        self.key = clean(key).isEmpty ? nil : clean(key)
        self.duration = duration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        self.added = added
        self.localRecording = localRecording
        haystack = Self.fold([clean(title), clean(artist), clean(album), clean(genre)].joined(separator: "\n"))
    }

    init(_ track: DjayTrack) {
        self.init(
            id: track.id, title: track.title, artist: track.artist, album: track.album, genre: track.genre,
            bpm: track.bpm, key: track.key, duration: track.duration, added: track.addedDate,
            localRecording: track.unambiguousLocalRecording
        )
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    var subtitle: String {
        var parts: [String] = []
        if !artist.isEmpty {
            parts.append(artist)
        }
        if let bpm {
            parts.append(String(Int(bpm.rounded())))
        }
        if let key {
            parts.append(key)
        }
        if let duration {
            parts.append(Self.clock(duration))
        }
        return parts.joined(separator: " · ")
    }

    static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        let hours = total / 3600, minutes = total % 3600 / 60, rest = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, rest)
        }
        return String(format: "%d:%02d", minutes, rest)
    }
}

/// One visible row. `id` is unique inside its source even when the same track repeats.
struct BrowserEntry: Equatable, Sendable {
    let id: String
    let track: BrowserTrack
}

enum BrowserSource: Hashable, Sendable {
    case library
    case history
    case playlist(String)
    case linked
}

struct BrowserPlaylist: Equatable, Sendable {
    let id: String
    let name: String
    let entries: [BrowserEntry]
    /// Playlist items whose track is absent from the library copy.
    let missing: Int
    var children: [String] = []
}

struct RigCatalog: Equatable, Sendable {
    static let empty = RigCatalog(tracks: [], playlists: [], history: [], historyMissing: 0)

    let tracks: [BrowserEntry]
    let playlists: [BrowserPlaylist]
    let history: [BrowserEntry]
    let historyMissing: Int
    let keys: [String]
    let genres: [String]
    private let playlistIndices: [String: Int]

    init(tracks: [BrowserEntry], playlists: [BrowserPlaylist], history: [BrowserEntry], historyMissing: Int) {
        self.tracks = tracks
        self.playlists = playlists
        self.history = history
        self.historyMissing = historyMissing
        playlistIndices = Dictionary(
            playlists.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first }
        )
        keys = Set(tracks.compactMap(\.track.key)).sorted { BrowserSort.keyOrder($0, $1) }
        genres = Set(tracks.map(\.track.genre).filter { !$0.isEmpty }).sorted {
            $0.localizedStandardCompare($1) == .orderedAscending
        }
    }

    /// Gives each repeat of a track id its own row id so selection stays unambiguous.
    static func entries(_ tracks: [BrowserTrack], prefix: String = "") -> [BrowserEntry] {
        var seen: [String: Int] = [:]
        return tracks.map { track in
            let count = seen[track.id, default: 0] + 1
            seen[track.id] = count
            return BrowserEntry(id: prefix + (count == 1 ? track.id : "\(track.id)#\(count)"), track: track)
        }
    }

    /// Collection crates and any Favorites playlists actually present in the copy. djay's
    /// separate UI shortcuts and service favorites are not part of this catalog.
    private static func collectionPlaylists(
        _ snapshot: DjayLibrarySnapshot, tracks: [String: BrowserTrack]
    ) -> [BrowserPlaylist] {
        let root = DjayLibrarySnapshot.rootPlaylistID
        let byID = Dictionary(snapshot.playlists.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var parents: [String: String] = [:]
        for folder in snapshot.playlists where folder.kind == .folder {
            for child in folder.childIDs where parents[child] == nil {
                parents[child] = folder.id
            }
        }
        var childIDs: [String: [String]] = [:]
        for playlist in snapshot.playlists where playlist.id != root {
            if let parent = playlist.parentID, byID[parent]?.kind == .folder {
                parents[playlist.id] = parent
            }
            if let parent = parents[playlist.id] {
                childIDs[parent, default: []].append(playlist.id)
            }
        }
        func label(_ playlist: DjayPlaylist) -> String {
            let name = playlist.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return name.isEmpty ? (playlist.kind == .folder ? "Untitled folder" : "Untitled playlist") : name
        }
        func path(_ playlist: DjayPlaylist) -> String {
            var labels = [label(playlist)]
            var seen: Set<String> = [playlist.id, root]
            var parentID = parents[playlist.id]
            while let id = parentID, seen.insert(id).inserted, let parent = byID[id] {
                labels.append(label(parent))
                parentID = parents[id]
            }
            return labels.reversed().joined(separator: " / ")
        }
        var names: [String: Int] = [:]
        return snapshot.playlists.compactMap { playlist in
            guard playlist.id != root else { return nil }
            let base = path(playlist)
            names[base, default: 0] += 1
            let resolved = playlist.trackIDs.compactMap { tracks[$0] }
            let members = childIDs[playlist.id] ?? []
            let memberSet = Set(members)
            let ordered = playlist.childIDs.filter { memberSet.contains($0) }
            let orderedSet = Set(ordered)
            return BrowserPlaylist(
                id: playlist.id, name: names[base] == 1 ? base : "\(base) (\(names[base] ?? 1))",
                entries: Self.entries(resolved, prefix: "p:"),
                missing: playlist.trackIDs.count - resolved.count,
                children: ordered + members.filter { !orderedSet.contains($0) }
            )
        }
    }

    init(snapshot: DjayLibrarySnapshot) {
        let library = snapshot.tracks.map(BrowserTrack.init)
        let tracks = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let playlists = Self.collectionPlaylists(snapshot, tracks: tracks)
        var history: [BrowserEntry] = []
        var missing = 0
        let plays = snapshot.historySessions.flatMap(\.plays).sorted {
            $0.startTime == $1.startTime ? $0.id > $1.id : $0.startTime > $1.startTime
        }
        for play in plays {
            if let track = play.trackID.flatMap({ tracks[$0] }) {
                history.append(BrowserEntry(id: "h:\(play.id)", track: track))
            } else if !(play.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "").isEmpty {
                let track = BrowserTrack(
                    id: "play:\(play.id)", title: play.title, artist: play.artist, duration: play.duration
                )
                history.append(BrowserEntry(id: "h:\(play.id)", track: track))
            } else {
                missing += 1
            }
        }
        self.init(
            tracks: Self.entries(library), playlists: playlists, history: history, historyMissing: missing
        )
    }

    private func playlist(_ id: String) -> BrowserPlaylist? {
        playlistIndices[id].map { playlists[$0] }
    }

    /// Walks the snapshot's folder edges once, even if the exported hierarchy is cyclic.
    private func descendants(of root: BrowserPlaylist) -> [BrowserPlaylist] {
        var result: [BrowserPlaylist] = []
        var seen: Set<String> = [root.id]
        var pending = Array(root.children.reversed())
        while let id = pending.popLast() {
            guard seen.insert(id).inserted, let child = playlist(id) else { continue }
            result.append(child)
            pending.append(contentsOf: child.children.reversed())
        }
        return result
    }

    func name(of source: BrowserSource) -> String {
        switch source {
        case .library: "Library"
        case .history: "History"
        case .linked: "djay window"
        case let .playlist(id): playlist(id)?.name ?? "Playlist"
        }
    }

    func entries(of source: BrowserSource) -> [BrowserEntry]? {
        switch source {
        case .library: return tracks
        case .history: return history
        case .linked: return nil
        case let .playlist(id):
            guard let selected = playlist(id) else { return nil }
            guard !selected.children.isEmpty else { return selected.entries }
            var entries = selected.entries
            for child in descendants(of: selected) {
                let prefix = "folder:\(child.id.utf8.count):\(child.id):"
                entries += child.entries.map { BrowserEntry(id: prefix + $0.id, track: $0.track) }
            }
            return entries
        }
    }

    func missing(in source: BrowserSource) -> Int {
        switch source {
        case .history: return historyMissing
        case let .playlist(id):
            guard let selected = playlist(id) else { return 0 }
            return descendants(of: selected).reduce(selected.missing) { $0 + $1.missing }
        default: return 0
        }
    }

    func contains(_ source: BrowserSource) -> Bool {
        switch source {
        case let .playlist(id): playlistIndices[id] != nil
        default: true
        }
    }
}

enum BrowserSort: String, CaseIterable, Sendable {
    case source, title, artist, bpm, key, added, duration

    var label: String {
        switch self {
        case .source: "Source order"
        case .title: "Title"
        case .artist: "Artist"
        case .bpm: "BPM"
        case .key: "Key"
        case .added: "Date added"
        case .duration: "Length"
        }
    }

    private enum Value {
        case number(Double)
        case text(String)

        func compare(_ other: Value) -> Int {
            switch (self, other) {
            case let (.number(left), .number(right)): return left == right ? 0 : (left < right ? -1 : 1)
            case let (.text(left), .text(right)):
                let order = left.localizedStandardCompare(right)
                return order == .orderedSame ? 0 : (order == .orderedAscending ? -1 : 1)
            case (.number, .text): return -1
            case (.text, .number): return 1
            }
        }
    }

    /// Camelot keys sort by number then letter; anything else sorts after them as text.
    static func keyOrder(_ left: String, _ right: String) -> Bool {
        keyValue(left).compare(keyValue(right)) < 0
    }

    private static func keyValue(_ key: String) -> Value {
        let digits = key.prefix { $0.isNumber }
        guard let number = Int(digits), let letter = key.dropFirst(digits.count).first?.uppercased(),
              letter == "A" || letter == "B", key.count == digits.count + 1 else { return .text(key) }
        return .number(Double(number * 2 + (letter == "B" ? 1 : 0)))
    }

    private func value(of track: BrowserTrack) -> Value? {
        switch self {
        case .source: nil
        case .title: .text(track.title)
        case .artist: track.artist.isEmpty ? nil : .text(track.artist)
        case .bpm: track.bpm.map(Value.number)
        case .key: track.key.map(Self.keyValue)
        case .added: track.added.map { .number($0.timeIntervalSince1970) }
        case .duration: track.duration.map(Value.number)
        }
    }

    /// Stable; rows without a value always sort last, in either direction.
    func sorted(_ entries: [BrowserEntry], descending: Bool) -> [BrowserEntry] {
        guard self != .source else { return descending ? entries.reversed() : entries }
        let decorated = entries.enumerated().map { item in
            (offset: item.offset, entry: item.element, value: value(of: item.element.track))
        }
        return decorated.sorted { left, right in
            switch (left.value, right.value) {
            case (nil, nil): return left.offset < right.offset
            case (nil, _?): return false
            case (_?, nil): return true
            case let (lhs?, rhs?):
                let order = lhs.compare(rhs)
                return order == 0 ? left.offset < right.offset : (descending ? order > 0 : order < 0)
            }
        }.map(\.entry)
    }
}

struct BrowserFilter: Equatable, Sendable {
    var bpmMin: Double?
    var bpmMax: Double?
    var key: String?
    var genre: String?

    var isActive: Bool {
        bpmMin != nil || bpmMax != nil || key != nil || genre != nil
    }

    func matches(_ track: BrowserTrack) -> Bool {
        if bpmMin != nil || bpmMax != nil {
            guard let bpm = track.bpm else { return false }
            if let bpmMin, bpm < bpmMin {
                return false
            }
            if let bpmMax, bpm > bpmMax {
                return false
            }
        }
        if let key, track.key?.caseInsensitiveCompare(key) != .orderedSame {
            return false
        }
        if let genre, BrowserTrack.fold(track.genre) != BrowserTrack.fold(genre) {
            return false
        }
        return true
    }
}

/// Search, filter and sort applied in that order; every word of the query must match.
func browserResults(
    _ entries: [BrowserEntry], query: String, filter: BrowserFilter, sort: BrowserSort, descending: Bool
) -> [BrowserEntry] {
    let words = BrowserTrack.fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
    let kept = words.isEmpty && !filter.isActive ? entries : entries.filter { entry in
        filter.matches(entry.track) && words.allSatisfy { entry.track.haystack.contains($0) }
    }
    return sort.sorted(kept, descending: descending)
}
