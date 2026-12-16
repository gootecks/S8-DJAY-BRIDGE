import Foundation
import S8Views

extension PanelSide {
    /// The two decks the physical A/C (left) and B/D (right) selector chooses between.
    var workspaceDecks: [Int] {
        self == .left ? [1, 3] : [2, 4]
    }

    var workspaceOpposite: PanelSide {
        self == .left ? .right : .left
    }

    var workspaceName: String {
        self == .left ? "left" : "right"
    }
}

extension RigPage {
    /// Pages backed by a `RigBrowser` list.
    var showsList: Bool {
        switch self {
        case .browser, .upNext, .requests, .parkingLot, .nextUp: true
        case .coach, .deck: false
        }
    }
}

extension RigReadout {
    /// The poll's positive loaded evidence, independent of metadata or estimated playback.
    func freshLoadedReading(for deck: Int) -> RigDeckReading? {
        guard health == "Live", source?.state == .receiving,
              let reading = deckReadings[deck], reading.hasLoadedTrack, !reading.loadUnknown,
              let age = reading.observationAgeMilliseconds, age >= 0, age < RigFeedState.maxObservationAge
        else { return nil }
        return reading
    }
}

extension RigWorkspace {
    /// Most detents one bridge event may move a list. Bounds a corrupt or runaway delta.
    static let maxDetentsPerEvent = 32

    static func clampedDetents(_ delta: Int) -> Int {
        min(max(delta, -maxDetentsPerEvent), maxDetentsPerEvent)
    }

    func browser(_ side: PanelSide) -> RigBrowser {
        side == .left ? left : right
    }

    func input(
        _ side: PanelSide, decks: [Int: DeckSnapshot], page override: RigPage? = nil,
        layout overrideLayout: RigPageLayout? = nil
    ) -> RigPageInput {
        let page = override ?? page(side)
        let layout = overrideLayout ?? layoutDocument.resolved(for: side)
        let displayed = deck(side)
        let sideDecks = side.workspaceDecks
        let other = sideDecks[displayed == sideDecks[0] ? 1 : 0]
        let isCoach = page == .coach
        // Coach shows the explicit mix pair in the main region; its footer still follows the display.
        let number = isCoach ? coachDeck(side) : displayed
        let current = decks[number] ?? DeckSnapshot(deck: number, notice: "No live deck data")
        let physicalPartner = decks[other] ?? DeckSnapshot(deck: other, notice: "No live deck data")
        let partner: DeckSnapshot? = if isCoach {
            decks[coachDeck(side.workspaceOpposite)]
        } else {
            // A blank snapshot is empty; known timing and feed notices are useful without a title.
            physicalPartner == DeckSnapshot(deck: other) ? nil : physicalPartner
        }
        var list = page.showsList ? browser(side).list(for: page) : nil
        if override == nil, let rows = list, let refused = protectedLoads[side]?.refusedLoad {
            let reason = refused.reason
            let status = switch reason {
            case .restartUnknown: "\(refused.affected) unknown since restart; load/eject empty decks off-air"
            case .unconfirmed: reason.rawValue
            default: "load refused — \(reason.rawValue)"
            }
            list = RigList(
                source: rows.source, rows: rows.rows, selection: rows.selection,
                message: "Deck \(deckLetter(refused.deck)): \(status)"
            )
        }
        var input = RigPageInput(page: page, deck: current, partner: partner, list: list, layout: layout)
        if isCoach {
            input.physicalPartner = physicalPartner
        }
        let canShowCard = override == nil && page == .deck && protectedLoads[side]?.refusedLoad == nil
        if canShowCard, let practice, practice.side == side, practice.deck == number {
            input.practice = practice.card
        } else if page == .deck, layout.deckMode == .waveform, number >= 3 {
            input.waveform = waveform(for: current)
        }
        return input
    }

    /// Waveform evidence may only accompany the matching snapshot from this poll.
    func waveform(for snapshot: DeckSnapshot) -> RigWaveformPresentation? {
        guard let observedReadout, observedReadout.freshLoadedReading(for: snapshot.deck) != nil,
              observedReadout.decks[snapshot.deck] == snapshot
        else { return nil }
        return waveforms.input(for: snapshot.deck)
    }

    func canZoomWaveform(on side: PanelSide) -> Bool {
        page(side) == .deck && deck(side) >= 3 && layoutDocument.resolved(for: side).deckMode == .waveform
    }

    func verifiedWaveformRevision(on side: PanelSide) -> UInt64? {
        guard canZoomWaveform(on: side) else { return nil }
        return waveforms.input(for: deck(side))?.verifiedDetailRevision
    }

    func zoomWaveform(_ direction: Int, on side: PanelSide) {
        turnWaveform(direction.signum() * RigWaveforms.countsPerButtonStep, on: side)
    }

    func turnWaveform(_ counts: Int, on side: PanelSide) {
        if canZoomWaveform(on: side), waveforms.adjustZoom(counts, deck: deck(side)) {
            objectWillChange.send()
        }
    }

    /// Previous or next page in `RigPage.allCases` order, wrapping at the ends.
    func step(_ delta: Int, on side: PanelSide) {
        let pages = RigPage.allCases
        guard let index = pages.firstIndex(of: page(side)) else { return }
        let count = pages.count
        show(pages[((index + delta) % count + count) % count], on: side)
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
