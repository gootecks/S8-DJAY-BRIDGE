import Foundation
import S8Views

/// The selected browser row as the values a queue stores. `trackID` is the djay track id, or nil
/// for rows that are not library tracks (linked rows, unresolved history plays).
struct SelectedRow: Equatable {
    let trackID: String?
    let title: String
    let subtitle: String
}

extension RigBrowser {
    // MARK: Pages

    func list(for page: RigPage) -> RigList {
        switch page {
        case .browser: browserList()
        case .upNext, .requests, .parkingLot: queueList(page)
        case .nextUp:
            RigList(
                source: page.title, rows: [], selection: nil,
                message: "Recommendations unavailable · no djaykit candidates"
            )
        case .coach, .deck: RigList(source: "", rows: [], selection: nil, message: nil)
        }
    }

    func move(_ delta: Int, on page: RigPage) {
        switch page {
        case .browser:
            if source == .linked {
                linked?.move(delta)
                return
            }
            let found = results(for: source)
            objectWillChange.send()
            cursors[source, default: BrowserCursor()].move(delta, in: found.lazy.map(\.id), window: window)
        case .upNext, .requests, .parkingLot:
            let items = queues.items(page)
            objectWillChange.send()
            queueCursors[page, default: BrowserCursor()].move(delta, in: items.lazy.map(\.id), window: window)
        case .coach, .deck, .nextUp:
            break
        }
    }

    /// Builds rows for the visible window only, so cost does not grow with the list.
    private func slice<Ids: RandomAccessCollection>(
        _ cursor: inout BrowserCursor, ids: Ids, row: (Int) -> RigListRow
    ) -> ([RigListRow], Int?) where Ids.Element == String, Ids.Index == Int {
        guard let selected = cursor.resolve(ids, window: window) else { return ([], nil) }
        let end = min(cursor.top + window, ids.count)
        return ((cursor.top ..< end).map(row), selected - cursor.top)
    }

    private func browserList() -> RigList {
        if source == .linked {
            return linked?.list ?? RigList(source: "djay window", rows: [], selection: nil, message: "Not attached")
        }
        let name = catalog.name(of: source)
        if catalog.tracks.isEmpty {
            switch loadState {
            case .idle, .loading:
                return RigList(source: name, rows: [], selection: nil, message: "Reading djay library…")
            case let .failed(reason):
                return RigList(source: name, rows: [], selection: nil, message: "djay library unavailable: \(reason)")
            case .ready:
                return RigList(source: name, rows: [], selection: nil, message: "No tracks in the djay library")
            }
        }
        let found = results(for: source)
        let total = sourceCount
        var cursor = cursors[source] ?? BrowserCursor()
        let (visible, selection) = slice(&cursor, ids: found.lazy.map(\.id)) { index in
            let entry = found[index]
            return RigListRow(id: entry.id, title: entry.track.title, subtitle: entry.track.subtitle)
        }
        cursors[source] = cursor
        var notes: [String] = []
        if found.isEmpty {
            notes.append(params.isNarrowed ? "No tracks match" : "No tracks in \(name)")
        } else {
            notes.append("Browse only")
        }
        let missing = catalog.missing(in: source)
        if missing > 0 {
            notes.append("\(missing) missing from library")
        }
        if case .failed = loadState {
            notes.append("reload failed")
        }
        let count = found.count == total ? "\(total)" : "\(found.count) of \(total)"
        return RigList(
            source: "\(name) · \(count)", rows: visible, selection: selection, message: notes.joined(separator: " · ")
        )
    }

    private func queueList(_ page: RigPage) -> RigList {
        let items = queues.items(page)
        var cursor = queueCursors[page] ?? BrowserCursor()
        let (visible, selection) = slice(&cursor, ids: items.lazy.map(\.id)) { index in
            let item = items[index]
            return RigListRow(id: item.id, title: item.title, subtitle: item.subtitle)
        }
        queueCursors[page] = cursor
        return RigList(
            source: "\(page.title) · \(items.count)", rows: visible, selection: selection,
            message: items.isEmpty ? "Empty. Add rows from the browser" : "Local list, not sent to djay"
        )
    }

    // MARK: Queue actions

    /// The selected row on `page`, if any. Only library tracks carry their djay track id: the
    /// entry id is never used, since it holds list prefixes and duplicate suffixes.
    private func selectedRow(on page: RigPage) -> SelectedRow? {
        guard page == .browser else { return nil }
        if source == .linked {
            guard let list = linked?.list, let selection = list.selection,
                  list.rows.indices.contains(selection) else { return nil }
            let row = list.rows[selection]
            return SelectedRow(trackID: nil, title: row.title, subtitle: row.subtitle)
        }
        let found = results(for: source)
        var cursor = cursors[source] ?? BrowserCursor()
        guard let index = cursor.resolve(found.lazy.map(\.id), window: window) else { return nil }
        cursors[source] = cursor
        let track = found[index].track
        return SelectedRow(
            trackID: track.id.hasPrefix("play:") ? nil : track.id, title: track.title, subtitle: track.subtitle
        )
    }

    var canAddSelection: Bool {
        selectedRow(on: .browser) != nil
    }

    @discardableResult
    func addSelected(to page: RigPage) -> Bool {
        guard RigQueues.pages.contains(page), let row = selectedRow(on: .browser) else { return false }
        return queues.add(trackID: row.trackID, title: row.title, subtitle: row.subtitle, to: page) != nil
    }

    private func selectedQueueItem(on page: RigPage) -> QueueItem? {
        guard RigQueues.pages.contains(page) else { return nil }
        let items = queues.items(page)
        var cursor = queueCursors[page] ?? BrowserCursor()
        guard let index = cursor.resolve(items.lazy.map(\.id), window: window) else { return nil }
        queueCursors[page] = cursor
        return items[index]
    }

    func hasQueueSelection(on page: RigPage) -> Bool {
        selectedQueueItem(on: page) != nil
    }

    func removeSelected(on page: RigPage) {
        if let item = selectedQueueItem(on: page) {
            queues.remove(item.id, from: page)
        }
    }

    /// Moves the selected queue item; the selection follows it.
    func reorderSelected(_ delta: Int, on page: RigPage) {
        if let item = selectedQueueItem(on: page) {
            queues.move(item.id, by: delta, in: page)
        }
    }

    func clear(_ page: RigPage) {
        queues.clear(page)
    }
}
