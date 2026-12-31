import S8Views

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

extension RigModel {
    /// A visible chip expires on its own deadline, not the slower deck polling cadence.
    var monitorDelayNanoseconds: UInt64 {
        let interval = needsAudienceMix ? 50.0 : 250.0
        guard replay == nil, !showingExample, workspace.page(.left) == .coach || workspace.page(.right) == .coach,
              let deadline = panels.readout.phraseLocks.lazy.map(\.expiresAt).min()
        else { return UInt64(interval * 1_000_000) }
        return UInt64(min(interval, max(1, deadline - RigMonotonicClock.now())) * 1_000_000)
    }

    func select(_ deck: Int, on side: RigSelection.Side) {
        guard replay == nil, !showingExample, side.decks.contains(deck) else { return }
        workspace.select(deck, on: side.panel)
        render()
    }

    func setBrowseRoute(_ route: RigBrowseRoute) {
        guard canChangeLayout else { return }
        workspace.browseRoute = route
    }

    func setLayoutDocument(_ document: RigLayoutDocument) {
        guard !isLocked else { return }
        apply(layout: document)
    }

    /// A promoted show's layout replaces the workspace layout once; later edits are not overwritten.
    func apply(layout: RigLayoutDocument?) {
        workspace.applyPresentation(shows.resolved, layout: layout)
    }

    var isLocked: Bool {
        preflight.locked
    }

    var showingExample: Bool {
        panels.example != nil
    }

    /// A locked restart can use an existing mapping, but cannot install or update it.
    var canStart: Bool {
        replay == nil && phase == .ready && hardware.isIdle && !hardware.needsRecovery
            && !showingExample && titleRefresh == nil
    }

    /// Stopping is disruptive, so it needs an explicit unlock. Quitting always cleans up regardless.
    var canStop: Bool {
        !isLocked && (phase == .starting || (phase == .ready && !hardware.isIdle))
    }

    var canChangeLayout: Bool {
        replay == nil && phase == .ready && hardware.isIdle && !isLocked
    }

    var canRetryRecovery: Bool {
        canChangeLayout && hardware.needsRecovery
    }

    var canRetryService: Bool {
        replay == nil && !isLocked && phase == .ready && !retryingService
            && titleRefresh == nil && !panels.readout.isServiceConnected
    }

    var lockedGuidance: String? {
        isLocked ? "Performance locked. Open Setup and unlock to change this." : nil
    }
}
