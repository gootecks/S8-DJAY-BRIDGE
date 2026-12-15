import Foundation
import S8Views

/// Binds a native Browse press to the list snapshot last submitted for this panel.
/// A submission is not acknowledgment from the S8, and a catalog row is not file proof (#160).
struct RigProtectedLoad {
    struct Selection: Equatable {
        let page: RigPage
        let source: BrowserSource?
        let occurrence: String
        let deck: Int

        init?(page: RigPage, source: BrowserSource?, list: RigList?, deck: Int) {
            guard let list, let index = list.selection, list.rows.indices.contains(index),
                  !list.rows[index].id.isEmpty else { return nil }
            self.page = page
            self.source = page == .browser ? source : nil
            occurrence = list.rows[index].id
            self.deck = deck
        }
    }

    enum Refusal: String {
        case changed = "list or target changed"
        case noSelection = "no displayed selection"
        case sourceUnverified = "source is browse only"
        case sourceStale = "library is not current"
        case targetUnverified = "target visibility unverified"
        case deckStale = "no fresh deck evidence"
        case playing = "target is playing"
        case occupied = "target is occupied"
        case exactLoadUnverified = "exact file and empty target unverified"
    }

    private struct Submission {
        let revision: UInt64
        let selection: Selection?
    }

    private var revision: UInt64 = 0
    private var submitted: Submission?
    var refusal: Refusal?

    mutating func invalidate() {
        revision &+= 1
        refusal = nil
    }

    mutating func forgetSubmission() {
        invalidate()
        submitted = nil
    }

    mutating func submit(_ selection: Selection?) {
        submitted = Submission(revision: revision, selection: selection)
    }

    func selectionRefusal(for current: Selection?) -> Refusal? {
        guard let submitted else { return .noSelection }
        guard submitted.revision == revision, submitted.selection == current else { return .changed }
        return current == nil ? .noSelection : nil
    }
}

extension RigWorkspace {
    /// Records the inputs handed to the panel output path; desktop previews never call this.
    func submitLoadContext(_ input: RigPageInput, on side: PanelSide) {
        guard browseRoute.owns(side), input.page.showsList else {
            protectedLoads[side]?.forgetSubmission()
            return
        }
        protectedLoads[side, default: RigProtectedLoad()].submit(
            RigProtectedLoad.Selection(page: input.page, source: browser(side).source, list: input.list,
                                       deck: input.deck.deck)
        )
    }

    /// An unbound native press on an independent list is a confirmation attempt, never a load or a cancel.
    func refuseProtectedLoad(on side: PanelSide) {
        let browser = browser(side)
        let page = page(side)
        let deck = deck(side)
        let list = browser.list(for: page)
        let current = RigProtectedLoad.Selection(page: page, source: browser.source, list: list, deck: deck)
        var load = protectedLoads[side, default: RigProtectedLoad()]
        load.refusal = load.selectionRefusal(for: current) ?? sourceRefusal(browser, page: page) ??
            targetRefusal(deck, on: side)
        protectedLoads[side] = load
    }

    private func sourceRefusal(_ browser: RigBrowser, page: RigPage) -> RigProtectedLoad.Refusal? {
        guard page == .browser, browser.source == .library,
              !browser.isSearching, browser.query.isEmpty else { return .sourceUnverified }
        return browser.loadState == .ready ? nil : .sourceStale
    }

    private func targetRefusal(_ deck: Int, on side: PanelSide) -> RigProtectedLoad.Refusal {
        // Only visible Deck B in Two Decks has even partial attended evidence. A panel's deck
        // number does not tell us whether that deck is visible in djay.
        guard deck == 2, pinnedDeck(side) != nil || isFollowing(side) else { return .targetUnverified }
        let now = ProcessInfo.processInfo.systemUptime
        guard let readout = observedReadout, let sampledAt = observedReadoutAt,
              let reading = readout.freshReading(deck), !reading.loadUnknown,
              let age = reading.observationAgeMilliseconds, now >= sampledAt,
              age + (now - sampledAt) * 1000 < RigFeedState.maxObservationAge else { return .deckStale }
        if reading.observedPlaying == true || readout.decks[deck]?.playing == true {
            return .playing
        }
        if reading.hasLoadedTrack {
            return .occupied
        }
        // "No track loaded" on the feed is not positive evidence of an empty, visible deck.
        // No runtime witness binds the exact local file, focus, Pause/Protect or post-load observation.
        return .exactLoadUnverified
    }
}
