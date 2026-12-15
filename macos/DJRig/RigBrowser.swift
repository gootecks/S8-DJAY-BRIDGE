import Combine
import DjayLibrary
import Foundation
import S8Views

/// One panel's view of djay's library. Loading is owned by the protected workspace route.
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

    struct Navigation {
        fileprivate let source: BrowserSource
        fileprivate let linkedTarget: LinkedTarget
        fileprivate let cursors: [BrowserSource: BrowserCursor]
        fileprivate let queueCursors: [RigPage: BrowserCursor]
    }

    typealias Loader = @Sendable () throws -> RigCatalog

    nonisolated static let defaultLoader: Loader = {
        try RigCatalog(snapshot: DjayLibrarySnapshot.load(databaseURL: DjayLibrarySnapshot.defaultDatabaseURL))
    }

    @Published private(set) var loadState = LoadState.idle
    @Published private(set) var catalog = RigCatalog.empty
    private(set) var source = BrowserSource.library
    /// Opt-in per panel, for this run only; bind the crate by catalog identity, never its name.
    @Published private(set) var announcementCrate: BrowserSource?
    private var options: [BrowserSource: BrowserParams] = [:]
    private var searchSession: SearchSession?
    private(set) var hasLoadedCatalog = false
    /// The page shown on this side. Linked polling runs only while it is `.browser`.
    @Published var focusPage = RigPage.browser {
        didSet { syncLinked() }
    }

    private var presentationActive = true

    /// What the linked source follows: the sidebar, or the main list while it has focus.
    @Published private(set) var linkedTarget = LinkedTarget.sidebar

    let queues: RigQueues
    private(set) var linked: LinkedLibrary?
    private let loader: Loader
    let window: Int
    private var generation = 0
    private var loadTask: Task<Void, Never>?
    private var localResults = RigBrowserLocalResults()
    var queueCursors: [RigPage: BrowserCursor] = [:]
    private(set) var nextUp: RigNextUpPresentation?
    private var nextUpRecording: String?
    private var nextUpSelection: String?
    private(set) var nextUpCursor = BrowserCursor()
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
        if loadState == .idle, focusPage != .nextUp {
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
            localResults.catalogChanged()
            searchSession?.position = nil
            // Prepare the visible source on receipt, before a render or detent asks for its rows.
            _ = results(for: source)
            hasLoadedCatalog = true
            loadState = .ready
        case let .failure(failure):
            loadState = .failed(failure.message)
        }
    }

    func presentNextUp(_ presentation: RigNextUpPresentation?) {
        guard nextUp != presentation else { return }
        objectWillChange.send()
        nextUp = presentation
        if let track = presentation?.reference?.load.track, track != nextUpRecording {
            nextUpRecording = track
            nextUpSelection = nil
            nextUpCursor = BrowserCursor()
        }
        if let rows = presentation?.rows, !rows.isEmpty {
            nextUpCursor.id = nextUpSelection
            _ = nextUpCursor.resolve(rows.lazy.map(\.trackID), window: window)
            nextUpSelection = nextUpSelection ?? nextUpCursor.id
        }
    }

    var isNextUpSelectionMissing: Bool {
        nextUpSelection != nextUpCursor.id
    }

    func moveNextUp(_ delta: Int) {
        guard let nextUp, !nextUp.rows.isEmpty else { return }
        objectWillChange.send()
        nextUpCursor.move(delta, in: nextUp.rows.lazy.map(\.trackID), window: window)
        nextUpSelection = nextUpCursor.id
    }

    // MARK: Sources and parameters

    func toggleAnnouncementCrate() {
        if source == announcementCrate {
            announcementCrate = nil
        } else if canChooseAnnouncementCrate {
            announcementCrate = source
        }
    }

    func select(_ next: BrowserSource) {
        guard next != source, sources.contains(next) || next == .library else { return }
        objectWillChange.send()
        _ = results(for: next)
        source = next
        syncLinked()
    }

    /// Chooses the djay list the linked source follows.
    func follow(_ target: LinkedTarget) {
        guard target != linkedTarget else { return }
        linkedTarget = target
        linked?.follow(target)
    }

    func setPresentation(on page: RigPage, active: Bool) {
        presentationActive = active
        if focusPage == page {
            syncLinked()
        } else {
            focusPage = page
        }
    }

    /// Reads djay only while the linked source is shown on an active browser page.
    private func syncLinked() {
        if presentationActive, source == .linked, focusPage == .browser {
            linked?.open()
        } else {
            linked?.close()
        }
    }

    /// Attaches or detaches the optional djay-window source.
    func attach(_ library: LinkedLibrary?) {
        guard library !== linked else { return }
        if source == .linked, library == nil {
            _ = results(for: .library)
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
        searchSession = SearchSession(
            source: source, options: options, cursors: localResults.cursors, position: visible
        )
    }

    func cancelSearch() {
        guard let session = searchSession else { return }
        // A synchronous observer can read the list during this notification. Notify before
        // touching the cache, so it cannot rebuild preview rows under restored options.
        objectWillChange.send()
        for changed in options.keys where options[changed] != session.options[changed] {
            localResults.invalidate(changed)
        }
        options = session.options
        source = session.source
        localResults.cursors = session.cursors
        localResults.clearPositions()
        localResults.setPosition(session.position, for: source)
        _ = results(for: source)
        searchSession = nil
        syncLinked()
    }

    func commitSearch() {
        guard searchSession != nil else { return }
        objectWillChange.send()
        if source != .linked {
            let current = position(in: results(for: source))
            if current.selection != nil {
                localResults.cursors[source] = current.cursor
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
        localResults.invalidate(source)
        _ = results(for: source)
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

    func captureNavigation() -> Navigation {
        Navigation(
            source: source, linkedTarget: linkedTarget, cursors: localResults.cursors, queueCursors: queueCursors
        )
    }

    /// Restores local anchors without undoing query edits, saved queue items, or djay's selection.
    func restoreNavigation(_ saved: Navigation) {
        objectWillChange.send()
        source = saved.source == .linked && linked == nil ? .library : saved.source
        localResults.cursors = saved.cursors
        queueCursors = saved.queueCursors
        localResults.clearPositions()
        _ = results(for: source)
        if source != .linked {
            syncLinked()
        }
        follow(saved.linkedTarget)
        if source == .linked {
            syncLinked()
        }
    }

    func results(for source: BrowserSource) -> [BrowserEntry] {
        localResults.entries(for: source, catalog: catalog, options: options[source] ?? BrowserParams())
    }

    func position(in found: [BrowserEntry]) -> Position {
        localResults.position(in: found, source: source, catalog: catalog, window: window, narrowed: params.isNarrowed)
    }

    func moveLocal(_ delta: Int) {
        let found = results(for: source)
        guard !found.isEmpty else { return }
        var cursor = position(in: found).cursor
        cursor.move(delta, in: found.lazy.map(\.id), window: window)
        objectWillChange.send()
        localResults.cursors[source] = cursor
        let position = Position(cursor: cursor, selection: cursor.index, missingSelection: false)
        localResults.setPosition(position, for: source)
    }

    var sourceCount: Int {
        localResults.sourceCount(for: source, catalog: catalog)
    }

    var missingCount: Int {
        localResults.missingCount(for: source, catalog: catalog)
    }
}
