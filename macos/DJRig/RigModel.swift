import Combine
import Foundation
import S8Views

struct RigSelection {
    enum Side {
        case left, right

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

@MainActor
final class RigModel: ObservableObject {
    enum Phase: Equatable {
        case recovering, ready, starting, stopping, quitting
    }

    let hardware = RigHardware()
    let service: RigService
    let sessionDetails = SessionDetailsStore()
    @Published private(set) var panels: RigPanels
    @Published private(set) var phase: Phase = .recovering
    @Published private(set) var layout: RigLayout
    @Published private(set) var exampleError: String?

    private static let layoutKey = "DJRig.layout"
    private let defaults: UserDefaults
    private let session = RigSession()
    private var monitor: Task<Void, Never>?
    private var operation: Task<Void, Never>?
    private var output = RigPanelOutput()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        service = RigService()
        let left = defaults.integer(forKey: RigSelection.Side.left.key)
        let right = defaults.integer(forKey: RigSelection.Side.right.key)
        panels = RigPanels(selection: RigSelection(left: left, right: right))
        layout = RigLayout(rawValue: defaults.string(forKey: Self.layoutKey) ?? "") ?? .standard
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
        guard !showingExample else { return }
        var selection = panels.selection
        guard selection.select(deck, on: side) else { return }
        panels.selection = selection
        defaults.set(deck, forKey: side.key)
        poll()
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
        perform(.starting) { await $0.start(layout: selectedLayout) }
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

    private func poll() {
        let running = phase == .ready && hardware.isRunning
        let readout = session.sample(
            running: running, selection: panels.selection, feedbackAvailable: hardware.feedbackAvailable
        )
        sessionDetails.observe(readout, at: ProcessInfo.processInfo.systemUptime)
        if readout != panels.readout {
            panels.readout = readout
            service.observe(readout)
        }
        guard let pair = output.next(session.selectedPanelPair) else { return }
        hardware.present(left: pair.left, right: pair.right)
    }
}
