import Combine
import DjayLibrary
import Foundation
import S8Views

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

    typealias Loader = @Sendable () throws -> RigCatalog

    nonisolated static let defaultLoader: Loader = {
        try RigCatalog(snapshot: DjayLibrarySnapshot.load(databaseURL: DjayLibrarySnapshot.defaultDatabaseURL))
    }

    @Published private(set) var loadState = LoadState.idle
    @Published private(set) var catalog = RigCatalog.empty
    @Published private(set) var source = BrowserSource.library
    @Published private(set) var options: [BrowserSource: BrowserParams] = [:]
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
    private var cache: [BrowserSource: [BrowserEntry]] = [:]
    var cursors: [BrowserSource: BrowserCursor] = [:]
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

    /// Reads the library again. Selections, searches and sorts are restored by row id.
    func reload() {
        start()
    }

    /// Waits for the read in flight. Tests use it; the app never blocks on it.
    func settle() async {
        await loadTask?.value
    }

    private func start() {
        generation += 1
        let current = generation
        let loader = loader
        loadState = .loading
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) { () -> Result<RigCatalog, LoadFailure> in
                do {
                    return try .success(loader())
                } catch {
                    return .failure(LoadFailure(message: error.localizedDescription))
                }
            }.value
            self?.finish(result, generation: current)
        }
    }

    private func finish(_ result: Result<RigCatalog, LoadFailure>, generation finished: Int) {
        guard finished == generation else { return }
        switch result {
        case let .success(loaded):
            catalog = loaded
            cache = [:]
            loadState = .ready
            if !loaded.contains(source) {
                select(.library)
            }
        case let .failure(failure):
            loadState = .failed(failure.message)
        }
    }

    // MARK: Sources and parameters

    var sources: [BrowserSource] {
        var all: [BrowserSource] = [.library, .history]
        all += catalog.playlists.map { BrowserSource.playlist($0.id) }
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
        if source == .linked {
            source = .library
        }
        linked?.close()
        linked = library
        library?.follow(linkedTarget)
        linkedForward = library?.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        objectWillChange.send()
    }

    var params: BrowserParams {
        options[source] ?? BrowserParams()
    }

    private func edit(_ change: (inout BrowserParams) -> Void) {
        var value = params
        change(&value)
        guard value != params else { return }
        options[source] = value
        cache[source] = nil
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

    func results(for source: BrowserSource) -> [BrowserEntry] {
        if let cached = cache[source] {
            return cached
        }
        let parameters = options[source] ?? BrowserParams()
        let found = browserResults(
            catalog.entries(of: source) ?? [], query: parameters.query, filter: parameters.filter,
            sort: parameters.sort, descending: parameters.descending
        )
        cache[source] = found
        return found
    }

    /// Rows matching the current source's search and filter, for the compact on-screen count.
    var resultCount: Int {
        source == .linked ? (linked?.list.rows.count ?? 0) : results(for: source).count
    }

    var sourceCount: Int {
        catalog.entries(of: source)?.count ?? 0
    }

    var status: String {
        switch loadState {
        case .idle: return "Not loaded"
        case .loading: return catalog.tracks.isEmpty ? "Reading library…" : "Reloading…"
        case let .failed(reason): return "Library unavailable: \(reason)"
        case .ready:
            if source == .linked {
                return linked?.list.message ?? "djay window"
            }
            let shown = resultCount, total = sourceCount
            return shown == total ? "\(total) tracks" : "\(shown) of \(total) tracks"
        }
    }
}
