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
    var isLocked: Bool {
        preflight.locked
    }

    var showingExample: Bool {
        panels.example != nil
    }

    /// A locked restart can use an existing mapping, but cannot install or update it.
    var canStart: Bool {
        phase == .ready && hardware.isIdle && !hardware.needsRecovery && !showingExample && titleRefresh == nil
    }

    /// Stopping is disruptive, so it needs an explicit unlock. Quitting always cleans up regardless.
    var canStop: Bool {
        !isLocked && (phase == .starting || (phase == .ready && !hardware.isIdle))
    }

    var canChangeLayout: Bool {
        phase == .ready && hardware.isIdle && !isLocked
    }

    var canRetryRecovery: Bool {
        canChangeLayout && hardware.needsRecovery
    }

    var canRetryService: Bool {
        !isLocked && phase == .ready && !retryingService && titleRefresh == nil && !panels.readout.isServiceConnected
    }

    var lockedGuidance: String? {
        isLocked ? "Performance locked. Open Setup and unlock to change this." : nil
    }
}
