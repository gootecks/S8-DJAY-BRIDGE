import Foundation

extension RigPageContent {
    static func phraseChip(_ input: RigPageInput) -> (text: String, color: RGB) {
        switch input.phraseLock {
        case .locked:
            ("PHRASE LOCKED", Palette.key)
        case let .offset(beats):
            (String(format: "PHRASE %+.1f", beats), Palette.amber)
        case nil:
            ("PHRASE · " + phraseHint(input.deck, input.partner), Palette.dim)
        }
    }

    private static func phraseHint(_ focus: DeckSnapshot, _ reference: DeckSnapshot?) -> String {
        guard let reference else { return "No reference" }
        if let missing = missingDeck(focus) ?? missingDeck(reference) {
            return missing
        }
        guard let incoming = focus.coach else { return "No Coach data for \(letter(focus.deck))" }
        guard let other = reference.coach else { return "No Coach data for \(letter(reference.deck))" }
        if let hint = transportHint(focus, reference) {
            return hint
        }
        guard let bpm = incoming.bpm else { return "No BPM for \(letter(focus.deck))" }
        guard let otherBPM = other.bpm else { return "No BPM for \(letter(reference.deck))" }
        // djaykit compares playback rates. Coach may report song BPM, so describe only the reported gap.
        if abs(bpm - otherBPM) > min(bpm, otherBPM) * 0.005 {
            return "BPM gap > 0.5%"
        }
        return sectionHint(incoming, other, focus: focus.deck, reference: reference.deck)
    }

    private static func transportHint(_ focus: DeckSnapshot, _ reference: DeckSnapshot) -> String? {
        if !focus.playing, !reference.playing {
            return "Play both decks"
        }
        if !focus.playing {
            return "Play \(letter(focus.deck))"
        }
        if !reference.playing {
            return "Play \(letter(reference.deck))"
        }
        if focus.loopActive == true {
            return "Exit loop on \(letter(focus.deck))"
        }
        if reference.loopActive == true {
            return "Exit loop on \(letter(reference.deck))"
        }
        if focus.loopActive == nil {
            return "Loop state unknown on \(letter(focus.deck))"
        }
        if reference.loopActive == nil {
            return "Loop state unknown on \(letter(reference.deck))"
        }
        return nil
    }

    private static func sectionHint(_ incoming: DeckCoach, _ other: DeckCoach, focus: Int, reference: Int) -> String {
        if incoming.bar == nil || incoming.beat == nil {
            return "No beat data for \(letter(focus))"
        }
        if other.bar == nil || other.beat == nil {
            return "No beat data for \(letter(reference))"
        }
        if incoming.section == nil {
            return "No section for \(letter(focus))"
        }
        if incoming.next == nil {
            return "No next section for \(letter(focus))"
        }
        return "No fresh prediction"
    }

    private static func missingDeck(_ deck: DeckSnapshot) -> String? {
        guard !isLoaded(deck) else { return nil }
        return deck.notice == "No track loaded" ? "Load \(letter(deck.deck))" : "No data for \(letter(deck.deck))"
    }
}
