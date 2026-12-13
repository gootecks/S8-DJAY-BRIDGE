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

struct RigPanelOutput {
    private var lastPair: RigDeckPair?

    mutating func next(for panels: RigPanels, running: Bool) -> RigDeckPair? {
        next(running ? panels.livePair : nil)
    }

    mutating func next(_ pair: RigDeckPair?) -> RigDeckPair? {
        guard pair != lastPair else { return nil }
        lastPair = pair
        return pair
    }
}

/// Sends only changed page pairs to the hardware: a changed page, list, layout or deck snapshot counts,
/// even when the physical deck pair is the same.
struct RigPageOutput {
    private var last: (left: RigPageInput, right: RigPageInput)?

    mutating func next(left: RigPageInput, right: RigPageInput) -> (left: RigPageInput, right: RigPageInput)? {
        if let last, last.left == left, last.right == right {
            return nil
        }
        last = (left, right)
        return (left, right)
    }

    /// Forgets what was sent so the next allowed render is delivered again.
    mutating func reset() {
        last = nil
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
    @Published private(set) var panels: RigPanels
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
    private var pollScheduled = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        service = RigService()
        workspace = RigWorkspace(defaults: defaults)
        panels = RigPanels()
        layout = RigLayout(rawValue: defaults.string(forKey: Self.layoutKey) ?? "") ?? .standard
        restoreSelection()
        mirrorSelection()
        hardware.onControl = { [weak self] line in self?.workspace.handle(line) }
        workspaceChanges = workspace.objectWillChange.sink { [weak self] _ in self?.schedulePoll() }
    }

    var showingExample: Bool {
        panels.example != nil
    }

    var canStart: Bool {
        canChangeLayout && !hardware.needsRecovery && !showingExample
    }

    var canStop: Bool {
        phase == .starting || (phase == .ready && !hardware.isIdle)
    }

    var canChangeLayout: Bool {
        phase == .ready && hardware.isIdle
    }

    var canRetryRecovery: Bool {
        canChangeLayout && hardware.needsRecovery
    }

    func launch() {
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

    func showExample() {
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
        panels.example = nil
        exampleError = nil
    }

    func startConfirmed() {
        guard canStart else { return }
        let selectedLayout = layout.rawValue
        let native = workspace.native
        perform(.starting) { await $0.start(layout: selectedLayout, native: native) }
    }

    func stop() {
        guard canStop else { return }
        perform(.stopping) { await $0.stop() }
    }

    func retryRecovery() {
        guard canRetryRecovery else { return }
        perform(.recovering) { await $0.recover() }
    }

    func shutdown() async {
        phase = .quitting
        monitor?.cancel()
        monitor = nil
        session.stop()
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
        sessionDetails.observe(readout, at: ProcessInfo.processInfo.systemUptime)
        if readout != panels.readout {
            panels.readout = readout
            service.observe(readout)
        }
        render()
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
