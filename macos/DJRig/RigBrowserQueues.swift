import Foundation
import S8Views

/// Where one list was last left: the selected row id wins, then its index, so a reload that
/// drops or reorders rows lands on the same row or the nearest one.
struct BrowserCursor: Equatable {
    var id: String?
    var index = 0
    var top = 0
    var anchor: String?

    /// Resolves against current row ids and returns the selected index, or nil for an empty list.
    /// O(1) while the selected row is still at its remembered index; a search only runs after the rows changed.
    mutating func resolve(_ ids: some RandomAccessCollection<String>, window: Int) -> Int? {
        guard !ids.isEmpty else {
            self = BrowserCursor()
            return nil
        }
        let selected = Self.locate(id, near: index, in: ids)
        top = Self.locate(anchor, near: top, in: ids)
        place(selected, of: ids, window: window)
        return selected
    }

    mutating func move(_ delta: Int, in ids: some RandomAccessCollection<String>, window: Int) {
        guard let current = resolve(ids, window: window) else { return }
        place(Self.offset(current, by: delta, count: ids.count), of: ids, window: window)
    }

    static func offset(_ current: Int, by delta: Int, count: Int) -> Int {
        let (sum, overflow) = current.addingReportingOverflow(delta)
        return min(max(overflow ? (delta < 0 ? 0 : .max) : sum, 0), count - 1)
    }

    private static func locate(_ id: String?, near index: Int, in ids: some RandomAccessCollection<String>) -> Int {
        let fallback = min(max(index, 0), ids.count - 1)
        let position = ids.index(ids.startIndex, offsetBy: fallback)
        if let id, ids[position] != id, let found = ids.firstIndex(of: id) {
            return ids.distance(from: ids.startIndex, to: found)
        }
        return fallback
    }

    private mutating func place(_ selected: Int, of ids: some RandomAccessCollection<String>, window: Int) {
        let size = max(window, 1)
        id = ids[ids.index(ids.startIndex, offsetBy: selected)]
        index = selected
        if selected < top {
            top = selected
        } else if selected - top >= size {
            top = selected - size + 1
        }
        top = min(max(top, 0), max(ids.count - size, 0))
        anchor = ids[ids.index(ids.startIndex, offsetBy: top)]
    }
}

struct QueueItem: Codable, Equatable, Identifiable {
    let id: String
    let trackID: String?
    let title: String
    let subtitle: String
}

/// The three local lists, shared by both sides so each panel sees the other's changes.
/// They are the rig's own notes: nothing here is sent to djay.
@MainActor
final class RigQueues: ObservableObject {
    static let pages: [RigPage] = [.upNext, .requests, .parkingLot]
    static let shared = RigQueues(defaults: .standard)

    private static let storageKey = "DJRig.queues.v1"

    @Published private(set) var lists: [RigPage: [QueueItem]] = [:]
    private let defaults: UserDefaults?

    /// Pass nil for a queue that lives only in memory.
    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        guard let data = defaults?.data(forKey: Self.storageKey),
              let stored = try? JSONDecoder().decode([String: [QueueItem]].self, from: data)
        else { return }
        for page in Self.pages {
            lists[page] = stored[page.rawValue] ?? []
        }
    }

    func items(_ page: RigPage) -> [QueueItem] {
        lists[page] ?? []
    }

    @discardableResult
    func add(trackID: String?, title: String, subtitle: String, to page: RigPage) -> QueueItem? {
        guard Self.pages.contains(page) else { return nil }
        let item = QueueItem(id: UUID().uuidString, trackID: trackID, title: title, subtitle: subtitle)
        lists[page, default: []].append(item)
        persist()
        return item
    }

    func remove(_ id: String, from page: RigPage) {
        guard let index = items(page).firstIndex(where: { $0.id == id }) else { return }
        lists[page]?.remove(at: index)
        persist()
    }

    /// Moves one item earlier (negative) or later (positive), stopping at the ends.
    func move(_ id: String, by delta: Int, in page: RigPage) {
        guard var list = lists[page], let from = list.firstIndex(where: { $0.id == id }) else { return }
        let target = BrowserCursor.offset(from, by: delta, count: list.count)
        guard target != from else { return }
        list.insert(list.remove(at: from), at: target)
        lists[page] = list
        persist()
    }

    func clear(_ page: RigPage) {
        guard !items(page).isEmpty else { return }
        lists[page] = []
        persist()
    }

    private func persist() {
        let stored = Dictionary(uniqueKeysWithValues: lists.map { ($0.key.rawValue, $0.value) })
        if let data = try? JSONEncoder().encode(stored) {
            defaults?.set(data, forKey: Self.storageKey)
        }
    }
}
