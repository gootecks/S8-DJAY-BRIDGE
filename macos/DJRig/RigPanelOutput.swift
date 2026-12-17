import S8Views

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

/// A page, list, layout or snapshot may change even when the physical deck pair is the same.
struct RigPageOutput {
    private var last: (left: RigPageInput, right: RigPageInput)?

    @MainActor
    mutating func render(
        _ workspace: RigWorkspace, decks: [Int: DeckSnapshot], present: (RigPageInput, RigPageInput) -> Void
    ) {
        let left = workspace.input(.left, decks: decks)
        let right = workspace.input(.right, decks: decks)
        let changed = next(left: left, right: right) != nil
        if changed {
            present(left, right)
        }
        // A browser notification can invalidate the load revision without changing either frame.
        workspace.submitLoadContext(left, on: .left, frameChanged: changed)
        workspace.submitLoadContext(right, on: .right, frameChanged: changed)
    }

    mutating func next(left: RigPageInput, right: RigPageInput) -> (left: RigPageInput, right: RigPageInput)? {
        if let last, last.left == left, last.right == right {
            return nil
        }
        last = (left, right)
        return (left, right)
    }

    mutating func reset() {
        last = nil
    }
}
