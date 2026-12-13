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
    /// Folded title, artist, album and genre, computed once so a keystroke never re-folds the library.
    let haystack: String

    init(
        id: String, title: String?, artist: String? = nil, album: String? = nil, genre: String? = nil,
        bpm: Double? = nil, key: String? = nil, duration: TimeInterval? = nil, added: Date? = nil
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
        haystack = Self.fold([clean(title), clean(artist), clean(album), clean(genre)].joined(separator: "\n"))
    }

    init(_ track: DjayTrack) {
        self.init(
            id: track.id, title: track.title, artist: track.artist, album: track.album, genre: track.genre,
            bpm: track.bpm, key: track.key, duration: track.duration, added: track.addedDate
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
}

struct RigCatalog: Equatable, Sendable {
    static let empty = RigCatalog(tracks: [], playlists: [], history: [], historyMissing: 0)

    let tracks: [BrowserEntry]
    let playlists: [BrowserPlaylist]
    let history: [BrowserEntry]
    let historyMissing: Int
    let keys: [String]
    let genres: [String]

    init(tracks: [BrowserEntry], playlists: [BrowserPlaylist], history: [BrowserEntry], historyMissing: Int) {
        self.tracks = tracks
        self.playlists = playlists
        self.history = history
        self.historyMissing = historyMissing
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

    init(snapshot: DjayLibrarySnapshot) {
        let library = snapshot.tracks.map(BrowserTrack.init)
        var names: [String: Int] = [:]
        let playlists = snapshot.playlists.filter { $0.kind != .folder }.map { playlist -> BrowserPlaylist in
            let trimmed = playlist.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let base = trimmed.isEmpty ? "Untitled playlist" : trimmed
            names[base, default: 0] += 1
            let resolved = playlist.trackIDs.compactMap { snapshot.track(id: $0) }
            return BrowserPlaylist(
                id: playlist.id, name: names[base] == 1 ? base : "\(base) (\(names[base] ?? 1))",
                entries: Self.entries(resolved.map(BrowserTrack.init), prefix: "p:"),
                missing: playlist.trackIDs.count - resolved.count
            )
        }
        var history: [BrowserEntry] = []
        var missing = 0
        let plays = snapshot.historySessions.flatMap(\.plays).sorted {
            $0.startTime == $1.startTime ? $0.id > $1.id : $0.startTime > $1.startTime
        }
        for play in plays {
            if let track = play.trackID.flatMap({ snapshot.track(id: $0) }) {
                history.append(BrowserEntry(id: "h:\(play.id)", track: BrowserTrack(track)))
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

    func name(of source: BrowserSource) -> String {
        switch source {
        case .library: "Library"
        case .history: "History"
        case .linked: "djay window"
        case let .playlist(id): playlists.first { $0.id == id }?.name ?? "Playlist"
        }
    }

    func entries(of source: BrowserSource) -> [BrowserEntry]? {
        switch source {
        case .library: tracks
        case .history: history
        case .linked: nil
        case let .playlist(id): playlists.first { $0.id == id }?.entries
        }
    }

    func missing(in source: BrowserSource) -> Int {
        switch source {
        case .history: historyMissing
        case let .playlist(id): playlists.first { $0.id == id }?.missing ?? 0
        default: 0
        }
    }

    func contains(_ source: BrowserSource) -> Bool {
        switch source {
        case let .playlist(id): playlists.contains { $0.id == id }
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
