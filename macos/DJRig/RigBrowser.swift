import Combine
import DjayLibrary
import Foundation
import S8Views

/// Browse-only view of djay's library for one panel side. It never loads a track.
@MainActor
final class RigBrowser: ObservableObject {
    enum LoadState: Equatable {
        case idle, loading, ready
        case failed(String)
    }

    private struct LoadFailure: Error, Sendable {
        let message: String
    }

    private struct SearchSession {
        let source: BrowserSource
        let options: [BrowserSource: BrowserParams]
        let cursors: [BrowserSource: BrowserCursor]
        var position: Position?
        var bpmText: [BrowserSource: [BrowserBPMLimit: String]] = [:]
    }

    private struct LocalScope {
        let entries: [BrowserEntry]
        let missing: Int
    }

    struct Position {
        let cursor: BrowserCursor
        let selection: Int?
        let missingSelection: Bool
    }

    typealias Loader = @Sendable () throws -> RigCatalog

    nonisolated static let defaultLoader: Loader = {
        try RigCatalog(snapshot: DjayLibrarySnapshot.load(databaseURL: DjayLibrarySnapshot.defaultDatabaseURL))
    }

    @Published private(set) var loadState = LoadState.idle
    @Published private(set) var catalog = RigCatalog.empty
    private(set) var source = BrowserSource.library
    private var options: [BrowserSource: BrowserParams] = [:]
    private var searchSession: SearchSession?
    private(set) var hasLoadedCatalog = false
    /// The page shown on this side. Linked polling runs only while it is `.browser`.
    @Published var focusPage = RigPage.browser {
        didSet { syncLinked() }
    }

    /// What the linked source follows: the sidebar, or the main list while it has focus.
    @Published private(set) var linkedTarget = LinkedTarget.sidebar

    let queues: RigQueues
    private(set) var linked: LinkedLibrary?
    private let loader: Loader
    let window: Int
    private var generation = 0
    private var loadTask: Task<Void, Never>?
    private var scopes: [BrowserSource: LocalScope] = [:]
    private var cache: [BrowserSource: [BrowserEntry]] = [:]
    private var cursors: [BrowserSource: BrowserCursor] = [:]
    private var positions: [BrowserSource: Position] = [:]
    var queueCursors: [RigPage: BrowserCursor] = [:]
    private var forwards: [AnyCancellable] = []
    private var linkedForward: AnyCancellable?

    /// Live linked browsing is attached by default; use the designated initializer with nil for a local-only browser.
    convenience init(loader: @escaping Loader = RigBrowser.defaultLoader, window: Int = 6) {
        self.init(queues: .shared, linked: LinkedLibrary(), loader: loader, window: window)
    }

    init(
        queues: RigQueues, linked: LinkedLibrary?,
        loader: @escaping Loader = RigBrowser.defaultLoader, window: Int = 6
    ) {
        self.queues = queues
        self.loader = loader
        self.window = max(window, 1)
        forwards.append(queues.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() })
        attach(linked)
    }

    // MARK: Loading

    /// Starts the first read of the library; later calls do nothing, whatever the outcome.
    func open() {
        if loadState == .idle {
            start()
        }
    }

    /// Reads the library again, keeping source options and row identity.
    @discardableResult
    func reload() -> Task<Void, Never> {
        start()
    }

    /// Waits for the read in flight. Tests use it; the app never blocks on it.
    func settle() async {
        await loadTask?.value
    }

    @discardableResult
    private func start() -> Task<Void, Never> {
        generation += 1
        let current = generation
        let loader = loader
        loadState = .loading
        loadTask?.cancel()
        let task = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) { () -> Result<RigCatalog, LoadFailure> in
                do {
                    return try .success(loader())
                } catch {
                    return .failure(LoadFailure(message: error.localizedDescription))
                }
            }.value
            self?.finish(result, generation: current)
        }
        loadTask = task
        return task
    }

    private func finish(_ result: Result<RigCatalog, LoadFailure>, generation finished: Int) {
        guard finished == generation else { return }
        switch result {
        case let .success(loaded):
            catalog = loaded
            scopes.removeAll()
            cache.removeAll()
            positions.removeAll()
            searchSession?.position = nil
            // Prepare the visible source on receipt, before a render or detent asks for its rows.
            prepareResults(for: source)
            hasLoadedCatalog = true
            loadState = .ready
        case let .failure(failure):
            loadState = .failed(failure.message)
        }
    }

    // MARK: Sources and parameters

    var sources: [BrowserSource] {
        var all: [BrowserSource] = [.library, .history]
        all += catalog.playlists.map { BrowserSource.playlist($0.id) }
        if !catalog.contains(source) {
            all.append(source)
        }
        if linked != nil {
            all.append(.linked)
        }
        return all
    }

    func name(of source: BrowserSource) -> String {
        catalog.name(of: source)
    }

    func select(_ next: BrowserSource) {
        guard next != source, sources.contains(next) || next == .library else { return }
        objectWillChange.send()
        prepareResults(for: next)
        source = next
        syncLinked()
    }

    /// Chooses the djay list the linked source follows.
    func follow(_ target: LinkedTarget) {
        guard target != linkedTarget else { return }
        linkedTarget = target
        linked?.follow(target)
    }

    /// Reads djay only while the linked source is shown on the browser page; otherwise it is closed.
    private func syncLinked() {
        if source == .linked, focusPage == .browser {
            linked?.open()
        } else {
            linked?.close()
        }
    }

    /// Attaches or detaches the optional djay-window source.
    func attach(_ library: LinkedLibrary?) {
        guard library !== linked else { return }
        if source == .linked, library == nil {
            prepareResults(for: .library)
            source = .library
        }
        linked?.close()
        linked = library
        library?.follow(linkedTarget)
        linkedForward = library?.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        syncLinked()
        objectWillChange.send()
    }
}

extension RigBrowser {
    // MARK: Search drafts

    var isSearching: Bool {
        searchSession != nil
    }

    private func beginPreviewChange() {
        objectWillChange.send()
        guard searchSession == nil else { return }
        let visible = position(in: results(for: source))
        searchSession = SearchSession(source: source, options: options, cursors: cursors, position: visible)
    }

    func cancelSearch() {
        guard let session = searchSession else { return }
        // A synchronous observer can read the list during this notification. Notify before
        // touching the cache, so it cannot rebuild preview rows under restored options.
        objectWillChange.send()
        for changed in options.keys where options[changed] != session.options[changed] {
            cache[changed] = nil
        }
        options = session.options
        source = session.source
        cursors = session.cursors
        positions.removeAll()
        positions[source] = session.position
        prepareResults(for: source)
        searchSession = nil
        syncLinked()
    }

    func commitSearch() {
        guard searchSession != nil else { return }
        objectWillChange.send()
        if source != .linked {
            let current = position(in: results(for: source))
            if current.selection != nil {
                cursors[source] = current.cursor
            }
        }
        searchSession = nil
    }

    var params: BrowserParams {
        options[source] ?? BrowserParams()
    }

    /// Query, sort and filter edits preview immediately; only Apply keeps the draft.
    func preview<Value: Equatable>(_ value: Value, at keyPath: WritableKeyPath<BrowserParams, Value>) {
        var next = params
        guard source != .linked, next[keyPath: keyPath] != value else { return }
        next[keyPath: keyPath] = value
        beginPreviewChange()
        setParams(next)
    }

    func bpmText(for limit: BrowserBPMLimit) -> String {
        searchSession?.bpmText[source]?[limit] ?? limit.text(in: params)
    }

    func previewBPM(_ text: String, for limit: BrowserBPMLimit) {
        guard source != .linked, text != bpmText(for: limit) else { return }
        beginPreviewChange()
        searchSession?.bpmText[source, default: [:]][limit] = text
        var next = params
        next[keyPath: limit.option] = BrowserBPMLimit.number(from: text)
        setParams(next)
    }

    func clearPreviewFilters() {
        guard source != .linked, filter.isActive else { return }
        beginPreviewChange()
        searchSession?.bpmText[source] = nil
        var next = params
        next.filter = BrowserFilter()
        setParams(next)
    }

    private func edit(_ change: (inout BrowserParams) -> Void) {
        var value = params
        change(&value)
        guard value != params else { return }
        objectWillChange.send()
        setParams(value)
    }

    private func setParams(_ value: BrowserParams) {
        guard value != params else { return }
        options[source] = value
        cache[source] = nil
        positions[source] = nil
        prepareResults(for: source)
    }

    var query: String {
        get { params.query }
        set { edit { $0.query = newValue } }
    }

    var sort: BrowserSort {
        get { params.sort }
        set { edit { $0.sort = newValue } }
    }

    var descending: Bool {
        get { params.descending }
        set { edit { $0.descending = newValue } }
    }

    var filter: BrowserFilter {
        get { params.filter }
        set { edit { $0.filter = newValue } }
    }
}

extension RigBrowser {
    // MARK: Local source and viewport

    private func scope(for source: BrowserSource) -> LocalScope {
        if let scope = scopes[source] {
            return scope
        }
        let scope = LocalScope(entries: catalog.entries(of: source) ?? [], missing: catalog.missing(in: source))
        scopes[source] = scope
        return scope
    }

    private func prepareResults(for source: BrowserSource) {
        guard source != .linked, cache[source] == nil else { return }
        let parameters = options[source] ?? BrowserParams()
        cache[source] = browserResults(
            scope(for: source).entries, query: parameters.query, filter: parameters.filter,
            sort: parameters.sort, descending: parameters.descending
        )
    }

    func results(for source: BrowserSource) -> [BrowserEntry] {
        prepareResults(for: source)
        return cache[source] ?? []
    }

    /// Reconciles once per result change, not once per frame or detent. A passive preview
    /// never forgets a filtered-out recording or viewport anchor.
    func position(in found: [BrowserEntry]) -> Position {
        if let cached = positions[source] {
            return cached
        }
        var remembered = cursors[source] ?? BrowserCursor()
        var visible = remembered
        let index = visible.resolve(found.lazy.map(\.id), window: window)
        let displaced = remembered.id != nil && remembered.id != visible.id
        let missing = displaced && !scope(for: source).entries.contains { $0.id == remembered.id }
        if index != nil {
            if !displaced {
                remembered.id = visible.id
                remembered.index = visible.index
            }
            remembered.top = visible.top
            if remembered.anchor == nil {
                remembered.anchor = visible.anchor
            }
            cursors[source] = remembered
        }
        let position = Position(cursor: visible, selection: missing ? nil : index, missingSelection: missing)
        positions[source] = position
        return position
    }

    func moveLocal(_ delta: Int) {
        let found = results(for: source)
        guard !found.isEmpty else { return }
        var cursor = position(in: found).cursor
        cursor.move(delta, in: found.lazy.map(\.id), window: window)
        objectWillChange.send()
        cursors[source] = cursor
        positions[source] = Position(cursor: cursor, selection: cursor.index, missingSelection: false)
    }

    /// Rows matching the current source's search and filter, for the compact on-screen count.
    var resultCount: Int {
        source == .linked ? (linked?.list.rows.count ?? 0) : results(for: source).count
    }

    var sourceCount: Int {
        scope(for: source).entries.count
    }

    var missingCount: Int {
        scope(for: source).missing
    }
}
