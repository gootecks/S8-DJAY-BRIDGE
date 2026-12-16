import Foundation

/// Search, sort and filter chosen for one source. Each source keeps its own.
struct BrowserParams: Equatable {
    var query = ""
    var sort: BrowserSort = .source
    var descending = false
    var filter = BrowserFilter()

    var isNarrowed: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || filter.isActive
    }
}

enum BrowserBPMLimit: Hashable {
    case minimum, maximum

    var option: WritableKeyPath<BrowserParams, Double?> {
        switch self {
        case .minimum: \.filter.bpmMin
        case .maximum: \.filter.bpmMax
        }
    }

    func text(in params: BrowserParams) -> String {
        guard let value = params[keyPath: option] else { return "" }
        return Int(exactly: value).map(String.init) ?? String(value)
    }

    static func number(from text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespaces)).flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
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
