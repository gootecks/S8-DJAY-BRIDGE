import Foundation
import S8Views

extension RigWorkspace {
    /// Most detents one bridge event may move a list. Bounds a corrupt or runaway delta.
    static let maxDetentsPerEvent = 32

    static func clampedDetents(_ delta: Int) -> Int {
        min(max(delta, -maxDetentsPerEvent), maxDetentsPerEvent)
    }

    func input(_ side: PanelSide, decks: [Int: DeckSnapshot]) -> RigPageInput {
        let page = page(side)
        // Coach shows the explicit mix pair, not whichever decks the panels happen to display.
        let isCoach = page == .coach
        let number = isCoach ? coachDeck(side) : deck(side)
        let current = decks[number] ?? DeckSnapshot(deck: number, notice: "No live deck data")
        let partnerNumber: Int = if isCoach {
            coachDeck(side.workspaceOpposite)
        } else {
            side.workspaceDecks.first { $0 != number } ?? number
        }
        let partner = decks[partnerNumber].flatMap { isCoach || $0.hasTrack ? $0 : nil }
        return RigPageInput(
            page: page, deck: current, partner: partner,
            list: page.showsList ? browser(side).list(for: page) : nil, layout: layoutDocument.resolved(for: side)
        )
    }

    /// Previous or next page in `RigPage.allCases` order, wrapping at the ends.
    func step(_ delta: Int, on side: PanelSide) {
        let pages = RigPage.allCases
        guard let index = pages.firstIndex(of: page(side)) else { return }
        let count = pages.count
        show(pages[((index + delta) % count + count) % count], on: side)
    }

    /// Direct display button 2, 3, 6 or 7: Coach first, then the pages in order.
    func showDirect(slot: Int, on side: PanelSide) {
        let pages = RigPage.allCases
        guard let index = Self.directSlots.firstIndex(of: slot), pages.indices.contains(index) else { return }
        show(pages[index], on: side)
    }

    /// Moves the list by the signed detent count, clamped to `maxDetentsPerEvent`.
    /// Every event applies on its own, so a reversal takes effect at once.
    func browse(_ delta: Int, on side: PanelSide) {
        let detents = Self.clampedDetents(delta)
        guard detents != 0 else { return }
        if !page(side).showsList, !overlay(.browser, on: side, automatic: true) {
            return
        }
        browser(side).move(detents, on: page(side))
    }
}
