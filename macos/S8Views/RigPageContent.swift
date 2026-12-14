import CoreGraphics
import Foundation

/// Coach and list page bodies plus helpers shared with the deck page and footer.
enum RigPageContent {
    static let rowHeight: CGFloat = 34

    /// A deck counts as loaded when any real track datum exists, even without a title or artist.
    static func isLoaded(_ deck: DeckSnapshot) -> Bool {
        deck.hasTrack || deck.duration != nil || deck.elapsed != nil || deck.remaining != nil
            || deck.bpm != nil || deck.key != nil || deck.analysis != nil
    }

    /// Decks 1-4 are labelled A-D, matching the DJ software; other numbers keep their digits.
    static func deckName(_ deck: Int) -> String {
        guard (1 ... 4).contains(deck) else { return "DECK \(deck)" }
        return "DECK " + String(UnicodeScalar(UInt8(64 + deck)))
    }

    static let endingThreshold: Double = 30

    struct Timing: Equatable {
        let text: String
        let known: Bool
        let ending: Bool
    }

    /// Remaining time or progress only from real data; playback estimates are labelled, gaps say "Time unknown".
    static func timing(_ deck: DeckSnapshot) -> Timing {
        let total = deck.totalDuration
        let remaining = deck.remaining ?? total.flatMap { total in deck.position.map { max(0, total - $0) } }
        let estimate = deck.playbackInferred ? " est." : ""
        if let remaining {
            if deck.playing, remaining <= endingThreshold {
                let text = remaining < 1 ? "ENDED" : "ENDING " + DeckTime.format(remaining, negative: true)
                return Timing(text: text + estimate, known: true, ending: true)
            }
            var text = DeckTime.format(remaining, negative: true) + " left"
            if let total, total > 0, let position = deck.position {
                text += " (\(Int((min(1, position / total) * 100).rounded(.down)))%)"
            }
            return Timing(text: text + estimate, known: true, ending: false)
        }
        if let position = deck.position {
            let text = "at " + DeckTime.format(position) + ", length unknown" + estimate
            return Timing(text: text, known: true, ending: false)
        }
        return Timing(text: "Time unknown", known: false, ending: false)
    }

    static func status(_ deck: DeckSnapshot) -> String {
        let text = deck.playing ? "PLAYING" : "PAUSED"
        return deck.playbackInferred ? "\(text) (EST.)" : text
    }

    private static func tempo(_ text: String?) -> Double? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        let number = text.hasSuffix(" BPM") ? text.dropLast(4) : text[...]
        guard let bpm = Double(number), bpm.isFinite, bpm > 0 else { return nil }
        return bpm
    }

    // MARK: Coach

    static func drawCoach(_ canvas: Canvas, _ deck: DeckSnapshot, _ partner: DeckSnapshot?, in rect: CGRect) {
        let gap: CGFloat = 8
        let column = (rect.width - 16 - gap) / 2
        let first = CGRect(x: rect.minX + 8, y: rect.minY, width: column, height: rect.height)
        drawColumn(canvas, deck, in: first)
        if let partner {
            drawColumn(canvas, partner, in: first.offsetBy(dx: column + gap, dy: 0))
        } else {
            let style = TextStyle(size: 13, bold: true, color: Palette.faint, maxWidth: column)
            canvas.text("No partner deck", at: CGPoint(x: first.maxX + gap, y: rect.minY + 17), style)
        }
        let lines = [scopeLine(deck, partner)] + evidence(deck, partner)
        let evidenceTop = rect.maxY - CGFloat(lines.count) * 18 - 4
        let missing = lines.last?.hasPrefix("Pair evidence") == true
        let style = TextStyle(
            size: missing ? 12 : 13, bold: true, color: missing ? Palette.faint : Palette.text,
            maxWidth: rect.width - 16
        )
        for (index, line) in lines.enumerated() {
            canvas.text(line, at: CGPoint(x: rect.minX + 8, y: evidenceTop + CGFloat(index + 1) * 18 - 4), style)
        }
    }

    /// Names exactly which decks the evidence covers; no other provider or history is implied.
    static func scopeLine(_ deck: DeckSnapshot, _ partner: DeckSnapshot?) -> String {
        guard let partner else { return "Deck data only: \(letter(deck.deck))" }
        let pair = [deck.deck, partner.deck].sorted()
        let names = "\(letter(pair[0])) + \(letter(pair[1]))"
        return "\(names) only · Track tags, not audibility"
    }

    private static func letter(_ deck: Int) -> String {
        String(deckName(deck).dropFirst(5))
    }

    /// Compare track tags only. V2 playback and phase do not establish audibility or phrase alignment.
    static func evidence(_ deck: DeckSnapshot, _ partner: DeckSnapshot?) -> [String] {
        guard let partner, isLoaded(deck), isLoaded(partner) else {
            return ["Pair evidence needs track data on both decks"]
        }
        var lines: [String] = []
        if let mine = tempo(deck.bpm), let theirs = tempo(partner.bpm) {
            lines.append(String(format: "BPM gap %.1f", abs(mine - theirs)))
        }
        if let mine = deck.key, let theirs = partner.key, let relation = keyRelation(from: mine, to: theirs) {
            lines.append("Key \(mine) → \(theirs): \(relation)")
        }
        return lines.isEmpty ? ["Pair evidence needs BPM or Camelot keys on both decks"] : lines
    }

    /// Direction is from this panel's deck to its partner, not between the left and right columns.
    private static func keyRelation(from source: String, to target: String) -> String? {
        guard let origin = camelotKey(source), let destination = camelotKey(target) else { return nil }
        if origin.mode != destination.mode {
            return origin.step == destination.step ? "RELATIVE" : "NO SIMPLE STEP"
        }
        return switch (destination.step - origin.step + 12) % 12 {
        case 0: "SAME"
        case 1: "+1"
        case 11: "−1"
        default: "NO SIMPLE STEP"
        }
    }

    private static func camelotKey(_ key: String) -> (step: Int, mode: Character)? {
        let step = key.dropLast()
        guard let mode = key.last, mode == "A" || mode == "B", step.first != "0",
              step.utf8.allSatisfy({ (48 ... 57).contains($0) }),
              let number = Int(step), (1 ... 12).contains(number)
        else { return nil }
        return (number, mode)
    }

    private static func drawColumn(_ canvas: Canvas, _ deck: DeckSnapshot, in rect: CGRect) {
        let label = TextStyle(size: 12, bold: true, color: Palette.amber)
        canvas.text(deckName(deck.deck), at: CGPoint(x: rect.minX, y: rect.minY + 17), label)
        guard isLoaded(deck) else {
            let style = TextStyle(size: 13, bold: true, color: Palette.faint, maxWidth: rect.width)
            canvas.text(deck.notice ?? "Track data unavailable", at: CGPoint(x: rect.minX, y: rect.minY + 40), style)
            return
        }
        let titleStyle = TextStyle(size: 15, bold: true, color: Palette.text, maxWidth: rect.width)
        let titleLines = canvas.wrap(deck.title ?? "Unknown title", titleStyle, maxWidth: rect.width, maxLines: 2)
        var cursor = rect.minY + 38
        for line in titleLines {
            canvas.text(line, at: CGPoint(x: rect.minX, y: cursor), titleStyle)
            cursor += 18
        }
        if let artist = deck.artist {
            let style = TextStyle(size: 12, color: Palette.dim, maxWidth: rect.width)
            canvas.text(artist, at: CGPoint(x: rect.minX, y: cursor), style)
            cursor += 20
        }
        let caption = TextStyle(size: 10, bold: true, color: Palette.dim)
        let value = TextStyle(size: 20, bold: true, color: Palette.text, maxWidth: rect.width / 2 - 4)
        var key = value
        key.color = Palette.key
        canvas.text("BPM", at: CGPoint(x: rect.minX, y: cursor + 6), caption)
        canvas.text(deck.bpm ?? "\u{2013}", at: CGPoint(x: rect.minX, y: cursor + 28), value)
        canvas.text("KEY", at: CGPoint(x: rect.minX + rect.width / 2, y: cursor + 6), caption)
        canvas.text(deck.key ?? "\u{2013}", at: CGPoint(x: rect.minX + rect.width / 2, y: cursor + 28), key)
    }

    // MARK: Lists

    static func drawList(_ canvas: Canvas, _ list: RigList?, in rect: CGRect, accent: RGB) {
        let left = rect.minX + 8
        let width = rect.width - 16
        guard let list else {
            let style = TextStyle(size: 15, bold: true, color: Palette.faint, align: .center, maxWidth: width)
            canvas.text("No list available", at: CGPoint(x: rect.midX, y: rect.midY), style)
            return
        }
        let source = TextStyle(size: 11, bold: true, color: Palette.dim, maxWidth: width)
        canvas.text(list.source.uppercased(), at: CGPoint(x: left, y: rect.minY + 15), source)
        var bottom = rect.maxY
        if let message = list.message, !message.isEmpty, !list.rows.isEmpty {
            let style = TextStyle(size: 11, bold: true, color: Palette.amber, maxWidth: width)
            canvas.text(message, at: CGPoint(x: left, y: rect.maxY - 6), style)
            bottom -= 18
        }
        let top = rect.minY + 22
        guard !list.rows.isEmpty else {
            let text = list.message ?? "No items"
            let style = TextStyle(size: 15, bold: true, color: Palette.dim, align: .center, maxWidth: width)
            let lines = canvas.wrap(text, style, maxWidth: width, maxLines: 3)
            for (index, line) in lines.enumerated() {
                canvas.text(line, at: CGPoint(x: rect.midX, y: rect.midY + CGFloat(index) * 20), style)
            }
            return
        }
        let visible = max(1, Int((bottom - top) / rowHeight))
        let selected = list.selection.flatMap { list.rows.indices.contains($0) ? $0 : nil }
        let first = firstVisible(count: list.rows.count, visible: visible, selected: selected)
        for (offset, row) in list.rows[first...].prefix(visible).enumerated() {
            let frame = CGRect(x: left, y: top + CGFloat(offset) * rowHeight, width: width, height: rowHeight - 2)
            drawRow(canvas, row, in: frame, selected: first + offset == selected, accent: accent)
        }
    }

    static func firstVisible(count: Int, visible: Int, selected: Int?) -> Int {
        guard let selected, selected >= visible else { return 0 }
        return min(selected - visible + 1, max(0, count - visible))
    }

    private static func drawRow(_ canvas: Canvas, _ row: RigListRow, in rect: CGRect, selected: Bool, accent: RGB) {
        if selected {
            canvas.fill(rect, Palette.selection, radius: 4)
            canvas.fill(CGRect(x: rect.minX, y: rect.minY + 3, width: 3, height: rect.height - 6), accent)
        }
        let title = TextStyle(size: 15, bold: true, color: Palette.text, maxWidth: rect.width - 14)
        canvas.text(row.title, at: CGPoint(x: rect.minX + 8, y: rect.minY + 14), title)
        guard !row.subtitle.isEmpty else { return }
        let subtitle = TextStyle(
            size: 11, color: selected ? Palette.selectionDim : Palette.dim, maxWidth: rect.width - 14
        )
        canvas.text(row.subtitle, at: CGPoint(x: rect.minX + 8, y: rect.minY + 28), subtitle)
    }
}
