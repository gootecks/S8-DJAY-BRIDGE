import Combine
import Foundation
import S8Views

struct RigSelection: Equatable {
    enum Side {
        case left, right

        var panel: PanelSide {
            self == .left ? .left : .right
        }

        private static let leftDecks = [1, 3]
        private static let rightDecks = [2, 4]

        var decks: [Int] {
            self == .left ? Self.leftDecks : Self.rightDecks
        }

        var key: String {
            switch self {
            case .left: "DJRig.leftDeck"
            case .right: "DJRig.rightDeck"
            }
        }
    }

    private(set) var left: Int
    private(set) var right: Int

    init(left: Int = 1, right: Int = 2) {
        self.left = Side.left.decks.contains(left) ? left : 1
        self.right = Side.right.decks.contains(right) ? right : 2
    }

    subscript(side: Side) -> Int {
        side == .left ? left : right
    }

    mutating func select(_ deck: Int, on side: Side) -> Bool {
        guard deck != self[side], side.decks.contains(deck) else { return false }
        switch side {
        case .left: left = deck
        case .right: right = deck
        }
        return true
    }
}

struct RigDeckPair: Equatable {
    let left: DeckSnapshot
    let right: DeckSnapshot
}

struct RigPanels {
    var selection = RigSelection()
    var readout = RigReadout(health: "Waiting for djaykit…", decks: [:])
    var example: DeckSnapshot?

    func laptopDeck(on side: RigSelection.Side) -> DeckSnapshot? {
        if let example {
            return side.decks.contains(example.deck) ? example : nil
        }
        return liveDeck(on: side)
    }

    var livePair: RigDeckPair {
        RigDeckPair(left: liveDeck(on: .left), right: liveDeck(on: .right))
    }

    private func liveDeck(on side: RigSelection.Side) -> DeckSnapshot {
        let deck = selection[side]
        return readout.decks[deck] ?? DeckSnapshot(deck: deck, notice: "No live deck data")
    }
}

@MainActor
final class RigModel: ObservableObject {
    enum Phase: Equatable {
        case recovering, ready, starting, stopping, quitting
    }

    let hardware = RigHardware()
    let service: RigService
    let sessionDetails = SessionDetailsStore()
    let workspace: RigWorkspace
    let preflight: RigPreflightMonitor
    let shows: RigShows
    let controls: RigControls
    /// The public audience scenes. They never read the private model; only `publishAudience` feeds them.
    let audience = AudienceManager()
    @Published private(set) var panels: RigPanels
    @Published private(set) var retryingService = false
    @Published private(set) var phase: Phase = .recovering
    @Published private(set) var layout: RigLayout
    @Published private(set) var exampleError: String?

    private static let layoutKey = "DJRig.layout"
    private static let migratedKey = "DJRig.pinsMigrated"
    private let defaults: UserDefaults
    private let session = RigSession()
    private var monitor: Task<Void, Never>?
    private var operation: Task<Void, Never>?
    private var output = RigPageOutput()
    private var workspaceChanges: AnyCancellable?
    private var forwarding: [AnyCancellable] = []
    private var pollScheduled = false
    private var serviceRetry: Task<Void, Never>?
    private var readoutUptime: TimeInterval?

    /// The shows, preflight and controls default to fresh instances; tests inject their own.
    /// They are optional so the main-actor initializers run here, never as default arguments.
    init(
        defaults: UserDefaults = .standard,
        shows: RigShows? = nil,
        preflight: RigPreflightMonitor? = nil,
        controls: RigControls? = nil
    ) {
        self.defaults = defaults
        service = RigService()
        workspace = RigWorkspace(defaults: defaults)
        panels = RigPanels()
        let preflight = preflight ?? RigPreflightMonitor()
        let shows = shows ?? RigShows()
        let controls = controls ?? RigControls()
        self.preflight = preflight
        self.shows = shows
        self.controls = controls
        layout = RigLayout(rawValue: defaults.string(forKey: Self.layoutKey) ?? "") ?? .standard
        restoreSelection()
        mirrorSelection()
        shows.isLocked = { [weak preflight] in preflight?.locked ?? false }
        preflight.$locked.removeDuplicates().assign(to: &audience.$locked)
        controls.attach(workspace: workspace, shows: shows, preflight: preflight)
        controls.confirmedPlaying = { [weak self] deck in self?.confirmedPlaying(deck) }
        hardware.onControl = { [weak controls] line in controls?.handle(line) }
        hardware.onControlEnd = { [weak controls] in controls?.bridgeDidStop() }
        workspaceChanges = workspace.objectWillChange.sink { [weak self] _ in self?.schedulePoll() }
        // Re-render this model, and so the views that observe it, whenever the lock changes.
        forwarding = [preflight.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }]
        // Only a promoted or restored show changes live state; staging and previews never do.
        shows.onPromote = { [weak self] document in self?.apply(layout: document.layout) }
        apply(layout: shows.resolved.layout)
    }

    var isLocked: Bool {
        preflight.locked
    }

    var showingExample: Bool {
        panels.example != nil
    }

    /// Starting is allowed while locked: it is how a crashed bridge is brought back during a show.
    var canStart: Bool {
        phase == .ready && hardware.isIdle && !hardware.needsRecovery && !showingExample
    }

    /// Stopping is disruptive, so it needs an explicit unlock. Quitting always cleans up regardless.
    var canStop: Bool {
        !isLocked && (phase == .starting || (phase == .ready && !hardware.isIdle))
    }

    /// Layout and Browse ownership are part of the locked performance configuration.
    var canChangeLayout: Bool {
        phase == .ready && hardware.isIdle && !isLocked
    }

    var canRetryRecovery: Bool {
        canChangeLayout && hardware.needsRecovery
    }

    var canRetryService: Bool {
        !isLocked && phase == .ready && !retryingService && !panels.readout.isServiceConnected
    }

    /// Why a control is unavailable because of the lock, or nil when the lock is not the reason.
    var lockedGuidance: String? {
        isLocked ? "Performance locked. Open Setup and unlock to change this." : nil
    }

    func launch() {
        preflight.start()
        session.start()
        service.start()
        monitor = Task { [weak self] in
            while !Task.isCancelled {
                self?.poll()
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
        }
        perform(.recovering) { await $0.recover() }
    }

    func select(_ deck: Int, on side: RigSelection.Side) {
        guard !showingExample, side.decks.contains(deck) else { return }
        workspace.select(deck, on: side.panel)
        render()
    }

    func chooseLayout(_ layout: RigLayout) {
        guard canChangeLayout, layout != self.layout else { return }
        self.layout = layout
        defaults.set(layout.rawValue, forKey: Self.layoutKey)
    }

    /// Browse ownership changes which controls the bridge consumes, so it follows the layout's rules.
    func setBrowseRoute(_ route: RigBrowseRoute) {
        guard canChangeLayout else { return }
        workspace.browseRoute = route
    }

    /// Edits the layout document unless the performance is locked.
    func setLayoutDocument(_ document: RigLayoutDocument) {
        guard !isLocked else { return }
        workspace.layoutDocument = document
    }

    func showExample() {
        guard !isLocked else { return }
        do {
            guard let url = Bundle.main.url(forResource: "Example", withExtension: "json") else {
                throw CocoaError(.fileNoSuchFile)
            }
            panels.example = try DeckSnapshot.load(url)
            exampleError = nil
        } catch {
            exampleError = "Couldn’t open the bundled example: \(error.localizedDescription)"
        }
    }

    func showLive() {
        guard !isLocked else { return }
        panels.example = nil
        exampleError = nil
    }

    func startConfirmed() {
        guard canStart else { return }
        let selectedLayout = layout.rawValue
        let browseRoute = workspace.browseRoute
        perform(.starting) { await $0.start(layout: selectedLayout, browseRoute: browseRoute) }
    }

    func stop() {
        guard canStop else { return }
        perform(.stopping) { await $0.stop() }
    }

    func retryRecovery() {
        guard canRetryRecovery else { return }
        perform(.recovering) { await $0.recover() }
    }

    /// Restarts the bundled djaykit supervisor after it gave up. Only one retry runs at a time.
    func retryService() {
        guard canRetryService else { return }
        retryingService = true
        serviceRetry = Task { [weak self] in
            guard let self else { return }
            await service.stop()
            if phase != .quitting, !Task.isCancelled {
                service.start()
            }
            retryingService = false
            serviceRetry = nil
        }
    }

    /// Normal quit, even while locked: stop controls first so nothing sends, then release everything.
    func shutdown() async {
        phase = .quitting
        monitor?.cancel()
        monitor = nil
        audience.shutdown()
        controls.cancel()
        preflight.stop()
        session.stop()
        serviceRetry?.cancel()
        await serviceRetry?.value
        async let stoppedService: Void = service.stop()
        await hardware.stop()
        await operation?.value
        await hardware.recover()
        await stoppedService
    }

    private func perform(_ phase: Phase, action: @escaping @MainActor (RigHardware) async -> Void) {
        self.phase = phase
        poll()
        operation = Task { [weak self, hardware] in
            guard self?.phase == phase else { return }
            await action(hardware)
            guard let self, self.phase == phase else { return }
            operation = nil
            self.phase = .ready
            poll()
        }
    }

    /// One-time migration of the legacy per-side deck choice. Only C/D choices become pins, since A/B is the
    /// default; an existing workspace pin wins. Legacy keys are removed, so a later unpin persists.
    private func restoreSelection() {
        guard !defaults.bool(forKey: Self.migratedKey) else { return }
        for side in [RigSelection.Side.left, .right] {
            let deck = defaults.integer(forKey: side.key)
            defaults.removeObject(forKey: side.key)
            guard workspace.pinnedDeck(side.panel) == nil, side.decks.last == deck else { continue }
            workspace.select(deck, on: side.panel)
        }
        defaults.set(true, forKey: Self.migratedKey)
    }

    /// The selection shown by the app is the workspace's displayed deck.
    private func mirrorSelection() {
        let selection = RigSelection(left: workspace.deck(.left), right: workspace.deck(.right))
        if selection != panels.selection {
            panels.selection = selection
        }
    }

    /// Coalesces workspace changes into one render on the next main run-loop turn.
    private func schedulePoll() {
        guard !pollScheduled else { return }
        pollScheduled = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            pollScheduled = false
            if phase != .quitting {
                render()
            }
        }
    }

    /// Samples the session and renders. Called by the periodic monitor and phase changes only.
    func poll() {
        mirrorSelection()
        let running = phase == .ready && hardware.isRunning
        let readout = session.sample(
            running: running, selection: panels.selection, feedbackAvailable: hardware.feedbackAvailable
        )
        let now = ProcessInfo.processInfo.systemUptime
        readoutUptime = now
        workspace.observe(readout)
        sessionDetails.observe(readout, at: now)
        if readout != panels.readout {
            panels.readout = readout
            service.observe(readout)
        }
        preflight.observeService(live: readout.isServiceConnected)
        publishAudience(now: now)
        render()
    }

    /// Confirmed playback for a deck, or nil when the reading is stale, inferred or unknown.
    private func confirmedPlaying(_ deck: Int) -> Bool? {
        guard phase == .ready, !showingExample else { return nil }
        return PerformanceEvidence.playing(
            deck: deck, readout: panels.readout, sampledAt: readoutUptime,
            now: ProcessInfo.processInfo.systemUptime
        )
    }

    /// Renders the workspace from the latest readout without sampling the session or feed.
    func render() {
        mirrorSelection()
        guard session.allowsPanels else {
            output.reset()
            return
        }
        let decks = panels.readout.decks
        guard let pair = output.next(
            left: workspace.input(.left, decks: decks), right: workspace.input(.right, decks: decks)
        ) else { return }
        hardware.present(left: pair.left, right: pair.right)
    }
}

private extension RigModel {
    /// A promoted show's layout replaces the workspace layout once; later edits are not overwritten.
    func apply(layout: RigLayoutDocument?) {
        guard let layout, workspace.layoutDocument != layout else { return }
        workspace.layoutDocument = layout
    }

    func publishAudience(now: TimeInterval) {
        guard phase == .ready, !showingExample else {
            audience.update(track: nil)
            return
        }
        audience.update(track: AudienceFeed.track(readout: panels.readout, sampledAt: readoutUptime, now: now))
    }
}
