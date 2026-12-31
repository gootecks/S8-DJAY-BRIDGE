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
        case .nextUp: nextUpList()
        case .coach, .deck, .audience: RigList(source: "", rows: [], selection: nil, message: nil)
        }
    }

    func movePage(_ direction: Int, on page: RigPage) {
        move(direction.signum() * window, on: page)
    }

    func move(_ delta: Int, on page: RigPage) {
        guard delta != 0 else { return }
        switch page {
        case .browser:
            if source == .linked {
                let limit = LinkedLibrary.maxPending
                linked?.move(min(max(delta, -limit), limit))
            } else {
                moveLocal(delta)
            }
        case .upNext, .requests, .parkingLot:
            let items = queues.items(page)
            objectWillChange.send()
            queueCursors[page, default: BrowserCursor()].move(delta, in: items.lazy.map(\.id), window: window)
        case .nextUp:
            moveNextUp(delta)
        case .coach, .deck, .audience:
            break
        }
    }

    /// Builds rows for the visible window only, so cost does not grow with the list.
    private func slice<Ids: RandomAccessCollection>(
        _ cursor: inout BrowserCursor, ids: Ids, row: (Int) -> RigListRow
    ) -> ([RigListRow], Int?) where Ids.Element == String, Ids.Index == Int {
        guard let selected = cursor.resolve(ids, window: window) else { return ([], nil) }
        let end = cursor.top + min(window, ids.count - cursor.top)
        return ((cursor.top ..< end).map(row), selected - cursor.top)
    }

    private func browserList() -> RigList {
        if source == .linked {
            guard let list = linked?.list else {
                return RigList(source: "Linked · djay", rows: [], selection: nil, message: "Linked browse unavailable")
            }
            return RigList(
                source: "Linked · \(list.source)", rows: list.rows, selection: list.selection, message: list.message
            )
        }
        let heading = localSourceHeading
        if !hasLoadedCatalog || !catalog.contains(source) || catalog.unavailableReason(source) != nil {
            return RigList(source: heading, rows: [], selection: nil, message: status)
        }
        let found = results(for: source)
        let position = position(in: found)
        let top = position.cursor.top
        let end = top + min(window, found.count - top)
        let visible = found[top ..< end].map {
            RigListRow(id: $0.id, title: $0.track.title, subtitle: $0.track.subtitle)
        }
        return RigList(
            source: "\(heading) · \(localCountLabel(shown: found.count))",
            rows: visible, selection: position.selection.map { $0 - top },
            message: browserListMessage(isEmpty: found.isEmpty, missingSelection: position.missingSelection)
        )
    }

    private func browserListMessage(isEmpty: Bool, missingSelection: Bool) -> String {
        var notes: [String] = []
        if case .failed = loadState {
            notes.append("Stale cache")
        } else if loadState == .loading {
            notes.append("Cached · reloading")
        }
        if missingSelection {
            notes.append("Selected row missing")
        }
        if isEmpty {
            notes.append(params.isNarrowed ? "No tracks match" : "No tracks in \(name(of: source))")
        } else {
            notes.append("Browse only")
        }
        let missing = missingCount
        if missing > 0 {
            if case .myFiles = source {
                notes.append("\(missing) unreadable")
            } else {
                notes.append("\(missing) missing from library")
            }
        }
        return notes.joined(separator: " · ")
    }

    private func nextUpList() -> RigList {
        guard let nextUp else {
            return RigList(
                source: RigPage.nextUp.title, rows: [], selection: nil,
                message: "Recommendations unavailable · no djaykit candidates"
            )
        }
        var cursor = nextUpCursor
        let (visible, selection) = slice(&cursor, ids: nextUp.rows.lazy.map(\.trackID)) { index in
            let candidate = nextUp.rows[index]
            return candidate.rendered(loaded: nextUp.loaded.contains(candidate.trackID))
        }
        let missing = !visible.isEmpty && isNextUpSelectionMissing
        return RigList(
            source: nextUp.reference?.heading ?? RigPage.nextUp.title, rows: visible,
            selection: missing ? nil : selection,
            message: missing ? "Selected row missing · Browse only" : nextUp.message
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

    private var localSourceHeading: String {
        if case .unsupported = source {
            return name(of: source)
        }
        let kind = source == announcementCrate ? "Announcements" : "Local"
        return "\(kind) · \(name(of: source))"
    }

    private func localCountLabel(shown: Int) -> String {
        let total = sourceCount
        return shown == total ? "\(total)" : "\(shown) of \(total)"
    }

    var status: String {
        if source == .linked {
            return linked?.list.message ?? "Linked browse unavailable"
        }
        if case .unsupported = source, let notice = sourceNotice {
            return notice
        }
        switch loadState {
        case .idle:
            return "Local library not loaded"
        case .loading:
            return hasLoadedCatalog ? "\(localSourceHeading) · reloading cache…" : "Reading local library…"
        case let .failed(reason):
            return hasLoadedCatalog
                ? "\(localSourceHeading) · stale cache: \(reason)"
                : "Library unavailable: \(reason)"
        case .ready:
            if let reason = catalog.unavailableReason(source) {
                return reason
            }
            guard catalog.contains(source) else { return "Local source missing from library" }
            return "\(localSourceHeading) · \(localCountLabel(shown: resultCount)) tracks"
        }
    }

    // MARK: Protected local loading

    var canChooseAnnouncementCrate: Bool {
        guard case .playlist = source else { return false }
        return !isSearching && loadState == .ready && catalog.contains(source) && sourceCount > 0
    }

    func allowsProtectedSource(on deck: Int) -> Bool {
        guard !isSearching, query.isEmpty else { return false }
        return source == .library || ((deck == 3 || deck == 4) && source == announcementCrate)
    }

    /// Exact catalog identity behind the current displayed occurrence, with no text matching.
    func displayedLocalTrack(occurrence: String, on deck: Int) -> BrowserTrack? {
        guard allowsProtectedSource(on: deck), loadState == .ready else { return nil }
        let rows = results(for: source)
        guard let index = position(in: rows).selection, rows.indices.contains(index),
              rows[index].id == occurrence, rows[index].track.localRecording != nil
        else { return nil }
        return rows[index].track
    }

    // MARK: Queue actions

    /// The selected row on `page`, if any. Only library tracks carry their djay track id: the
    /// entry id is never used, since it holds list prefixes and duplicate suffixes.
    private func selectedRow(on page: RigPage) -> SelectedRow? {
        guard page == .browser else { return nil }
        if source == .linked {
            guard let linked, linked.canCopySelection,
                  let selection = linked.list.selection, linked.list.rows.indices.contains(selection)
            else { return nil }
            let list = linked.list
            let row = list.rows[selection]
            return SelectedRow(trackID: nil, title: row.title, subtitle: row.subtitle)
        }
        guard loadState == .ready else { return nil }
        let found = results(for: source)
        guard let index = position(in: found).selection else { return nil }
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
