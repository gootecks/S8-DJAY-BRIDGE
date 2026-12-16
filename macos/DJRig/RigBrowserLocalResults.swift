import DjayLibrary
import S8Views

extension RigBrowser {
    struct Position {
        let cursor: BrowserCursor
        let selection: Int?
        let missingSelection: Bool
    }

    var sources: [BrowserSource] {
        var all: [BrowserSource] = [.library, .history, .favorites, .myFiles(nil)]
        all += catalog.files.folders.map { .myFiles($0) }
        all += catalog.playlists.map { BrowserSource.playlist($0.id) }
        if !catalog.contains(source) {
            all.append(source)
        }
        all += OnlineCatalog.allCases.map { .unsupported($0) }
        if linked != nil {
            all.append(.linked)
        }
        return all
    }

    func name(of source: BrowserSource) -> String {
        let name = catalog.name(of: source)
        if case .unsupported = source {
            return "\(name) · unsupported"
        }
        if hasLoadedCatalog, catalog.unavailableReason(source) != nil {
            return "\(name) · unavailable"
        }
        return name
    }

    /// Rows matching the current source's search and filter, for the compact on-screen count.
    var resultCount: Int {
        source == .linked ? (linked?.list.rows.count ?? 0) : results(for: source).count
    }
}

@MainActor
struct RigBrowserLocalResults {
    private struct Scope {
        let entries: [BrowserEntry]
        let missing: Int
    }

    var cursors: [BrowserSource: BrowserCursor] = [:]
    private var scopes: [BrowserSource: Scope] = [:]
    private var results: [BrowserSource: [BrowserEntry]] = [:]
    private var positions: [BrowserSource: RigBrowser.Position] = [:]

    mutating func catalogChanged() {
        scopes.removeAll()
        results.removeAll()
        clearPositions()
    }

    mutating func invalidate(_ source: BrowserSource) {
        results[source] = nil
        positions[source] = nil
    }

    mutating func clearPositions() {
        positions.removeAll()
    }

    mutating func setPosition(_ position: RigBrowser.Position?, for source: BrowserSource) {
        positions[source] = position
    }

    mutating func entries(
        for source: BrowserSource, catalog: RigCatalog, options: @autoclosure () -> BrowserParams
    ) -> [BrowserEntry] {
        guard source != .linked else { return [] }
        if let cached = results[source] {
            return cached
        }
        let options = options()
        let found = browserResults(
            scope(for: source, catalog: catalog).entries, query: options.query, filter: options.filter,
            sort: options.sort, descending: options.descending
        )
        results[source] = found
        return found
    }

    /// Reconciles once per result change. A passive preview never forgets a filtered-out row or anchor.
    mutating func position(
        in found: [BrowserEntry], source: BrowserSource, catalog: RigCatalog, window: Int,
        narrowed: @autoclosure () -> Bool
    ) -> RigBrowser.Position {
        if let cached = positions[source] {
            return cached
        }
        var remembered = cursors[source] ?? BrowserCursor()
        var visible = remembered
        let index = visible.resolve(found.lazy.map(\.id), window: window)
        let displaced = remembered.id != nil && remembered.id != visible.id
        let missing = displaced && !scope(for: source, catalog: catalog).entries.contains { $0.id == remembered.id }
        if index != nil, remembered.id == nil || (!displaced && !narrowed()) {
            remembered.id = visible.id
            remembered.index = visible.index
            remembered.top = visible.top
            remembered.anchor = remembered.anchor ?? visible.anchor
            cursors[source] = remembered
        }
        let position = RigBrowser.Position(cursor: visible, selection: missing ? nil : index, missingSelection: missing)
        positions[source] = position
        return position
    }

    mutating func sourceCount(for source: BrowserSource, catalog: RigCatalog) -> Int {
        scope(for: source, catalog: catalog).entries.count
    }

    mutating func missingCount(for source: BrowserSource, catalog: RigCatalog) -> Int {
        scope(for: source, catalog: catalog).missing
    }

    private mutating func scope(for source: BrowserSource, catalog: RigCatalog) -> Scope {
        if let scope = scopes[source] {
            return scope
        }
        let scope = Scope(entries: catalog.entries(of: source) ?? [], missing: catalog.missing(in: source))
        scopes[source] = scope
        return scope
    }
}
