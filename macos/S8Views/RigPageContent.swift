import CoreGraphics
import Foundation

/// Coach and list page bodies plus helpers shared with the deck page and footer.
enum RigPageContent {
    static let rowHeight: CGFloat = 34

    /// A deck counts as loaded when any real track datum exists, even without a title or artist.
    static func isLoaded(_ deck: DeckSnapshot) -> Bool {
        deck.hasTrack || deck.duration != nil || deck.elapsed != nil || deck.remaining != nil
            || deck.bpm != nil || deck.key != nil || deck.analysis != nil
            || deck.loopActive == true || deck.coach != nil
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
        if deck.loopActive == true {
            let position = deck.position.map { " · at " + DeckTime.format($0) + estimate } ?? ""
            return Timing(text: "LOOP ACTIVE" + position, known: true, ending: false)
        }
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
}

// MARK: - Coach

extension RigPageContent {
    private static func validTempo(_ bpm: Double) -> Bool {
        bpm.isFinite && bpm > 0
    }

    private static func tempo(_ text: String?) -> Double? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        let number = text.hasSuffix(" BPM") ? text.dropLast(4) : text[...]
        guard let bpm = Double(number), validTempo(bpm) else { return nil }
        return bpm
    }

    static func drawCoach(_ canvas: Canvas, _ input: RigPageInput, in rect: CGRect) {
        let deck = input.deck
        let reference = input.partner
        let left = rect.minX + 8
        let width = rect.width - 16
        let reserved = input.phraseLock.map {
            drawLockChip(canvas, $0, right: rect.maxX - 8, top: rect.minY + 3) + 8
        } ?? 0
        let header = TextStyle(size: 12, bold: true, color: Palette.amber, maxWidth: width - reserved)
        canvas.text(scopeLine(deck, reference), at: CGPoint(x: left, y: rect.minY + 16), header)

        let lines = pairLines(deck, reference)
        let compact = rect.height < 130
        let evidenceTop = rect.maxY - CGFloat(compact ? 1 : lines.count) * 16 - 22
        let column = (width - 8) / 2
        let first = CGRect(x: left, y: rect.minY + 21, width: column, height: evidenceTop - rect.minY - 21)
        drawColumn(canvas, deck, label: "FOCUS", in: first)
        if let reference {
            drawColumn(canvas, reference, label: "REFERENCE", in: first.offsetBy(dx: column + 8, dy: 0))
        }

        let style = TextStyle(size: 12, bold: true, color: Palette.text, maxWidth: width)
        if compact {
            canvas.text(lines.joined(separator: " · "), at: CGPoint(x: left, y: evidenceTop + 15), style)
        } else {
            for (index, line) in lines.enumerated() {
                canvas.text(line, at: CGPoint(x: left, y: evidenceTop + 15 + CGFloat(index) * 16), style)
            }
        }
        let warning = sustainedBassOverlap(deck, reference)
        if warning || !(isAudible(deck) && reference.map(isAudible) == true) {
            let status = warning ? "BASS OVERLAP · Reduce bass on one deck" : "Live mix not confirmed audible"
            let color = warning ? Palette.amber : Palette.dim
            let style = TextStyle(size: 11, bold: warning, color: color, maxWidth: width)
            canvas.text(status, at: CGPoint(x: left, y: rect.maxY - 7), style)
        }
    }

    private static func drawLockChip(_ canvas: Canvas, _ lock: RigPhraseLock, right: CGFloat, top: CGFloat) -> CGFloat {
        let text: String
        let color: RGB
        switch lock {
        case .locked:
            text = "PHRASE LOCKED"
            color = Palette.key
        case let .offset(beats):
            text = String(format: "PHRASE %+.1f", beats)
            color = Palette.amber
        }
        let style = TextStyle(size: 10, bold: true, color: color)
        let width = ceil(canvas.measure(text, style)) + 12
        let left = right - width
        canvas.fill(CGRect(x: left, y: top, width: width, height: 16), Palette.surface, radius: 3)
        canvas.text(text, at: CGPoint(x: left + 6, y: top + 12), style)
        return width
    }

    /// A configured mix pair is independent of whichever same-side deck is visible in the footer.
    static func scopeLine(_ deck: DeckSnapshot, _ reference: DeckSnapshot?) -> String {
        guard let reference else { return "MIX FOCUS \(letter(deck.deck)) · No reference" }
        let first = letter(min(deck.deck, reference.deck))
        let second = letter(max(deck.deck, reference.deck))
        let hasLiveEvidence = deck.coach != nil || reference.coach != nil
        return "MIX PAIR \(first) + \(second)" + (hasLiveEvidence ? "" : " · Track tags only")
    }

    static func letter(_ deck: Int) -> String {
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

    static func pairLines(_ deck: DeckSnapshot, _ reference: DeckSnapshot?) -> [String] {
        guard let reference, deck.coach != nil || reference.coach != nil else {
            return evidence(deck, reference)
        }
        guard isAudible(deck), isAudible(reference), let mine = deck.coach, let theirs = reference.coach else {
            return ["Live BPM/key need audible playback on both decks"]
        }

        var lines: [String] = []
        if let origin = mine.bpm, let target = theirs.bpm, validTempo(origin), validTempo(target) {
            let gap = String(format: "%+.1f", target - origin)
            lines.append("Live tempo: \(letter(reference.deck)) \(gap) BPM vs \(letter(deck.deck))")
        }
        if let origin = mine.key, let target = theirs.key, let relation = keyRelation(from: origin, to: target) {
            lines.append("Live key \(origin) → \(target): \(relation)")
        }
        return lines.isEmpty ? ["Live BPM/key unavailable for this pair"] : lines
    }

    private static func isAudible(_ deck: DeckSnapshot) -> Bool {
        guard deck.playing, let coach = deck.coach, coach.audible == true, let fader = coach.lineFader,
              fader > 0, fader <= 1
        else { return false }
        return hasStemSignal(coach.drums) || hasStemSignal(coach.bass)
            || hasStemSignal(coach.harmonic) || hasStemSignal(coach.vocals)
    }

    static func sustainedBassOverlap(_ deck: DeckSnapshot, _ reference: DeckSnapshot?) -> Bool {
        guard let reference, deck.deck != reference.deck, deck.bassClash, reference.bassClash,
              isAudible(deck), isAudible(reference)
        else { return false }
        return hasStemSignal(deck.coach?.bass) && hasStemSignal(reference.coach?.bass)
    }

    private static func hasStemSignal(_ value: Double?) -> Bool {
        stemLevel(value).map { $0 > 0 } == true
    }

    private static func stemLevel(_ value: Double?) -> Double? {
        guard let value, (0 ... 2).contains(value) else { return nil }
        return value / 2
    }

    static func phraseLines(_ coach: DeckCoach?) -> [String] {
        guard let coach else { return ["Phrase data unavailable"] }
        let section = coach.section?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var description = section
        if let bar = sectionBar(coach) {
            let (length, overflow) = bar.addingReportingOverflow((coach.barsToNext ?? 0) - 1)
            let total = !overflow && length >= bar ? "/\(length)" : ""
            description += " · Bar \(bar)\(total)"
        } else if let bar = coach.bar, bar > 0 {
            description += section.isEmpty ? "Deck bar \(bar)" : " · Deck bar \(bar)"
        }
        var lines = [description.isEmpty ? "Phrase data unavailable" : description]
        if let next = coach.next?.trimmingCharacters(in: .whitespacesAndNewlines), !next.isEmpty {
            let countdown = coach.barsToNext.map { " · in \($0) \($0 == 1 ? "bar" : "bars")" } ?? ""
            lines.append("Next: \(next)" + countdown)
        }
        return lines
    }

    private static func sectionBar(_ coach: DeckCoach) -> Int? {
        guard coach.section != nil, let bar = coach.barIn, bar > 0 else { return nil }
        return bar
    }

    /// djaykit supplies a section-relative bar, not inter-deck phase or alignment.
    static func phraseBlock(_ coach: DeckCoach) -> Int? {
        sectionBar(coach).map { ($0 - 1) % 16 }
    }

    private static func drawPhraseBar(_ canvas: Canvas, current: Int, left: CGFloat, top: CGFloat, width: CGFloat) {
        let step = width / 16
        for block in 0 ..< 16 {
            let progress = block < current ? Palette.key : Palette.surface
            let color = block == current ? Palette.amber : progress
            canvas.fill(CGRect(x: left + CGFloat(block) * step, y: top, width: step - 2, height: 5), color)
        }
    }

    /// Direction is from the mix focus deck to the configured reference.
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

    private static func drawColumn(_ canvas: Canvas, _ deck: DeckSnapshot, label: String, in rect: CGRect) {
        let caption = TextStyle(size: 10, bold: true, color: Palette.amber, maxWidth: rect.width)
        canvas.text("\(label) \(letter(deck.deck))", at: CGPoint(x: rect.minX, y: rect.minY + 12), caption)
        let details = TextStyle(size: 12, color: Palette.dim, maxWidth: rect.width)
        guard isLoaded(deck) else {
            let message = deck.notice == "No track loaded" ? "No track loaded" : "No deck-state"
            canvas.text(message, at: CGPoint(x: rect.minX, y: rect.minY + 30), details)
            return
        }
        let titleStyle = TextStyle(size: 15, bold: true, color: Palette.text, maxWidth: rect.width)
        let title = deck.title ?? deck.artist ?? "Unknown title"
        let maxLines = rect.height >= 72 && deck.coach == nil ? 2 : 1
        let titleLines = canvas.wrap(title, titleStyle, maxWidth: rect.width, maxLines: maxLines)
        var cursor = rect.minY + 30
        for line in titleLines {
            canvas.text(line, at: CGPoint(x: rect.minX, y: cursor), titleStyle)
            cursor += 17
        }
        if let coach = deck.coach {
            for line in phraseLines(coach) where cursor <= rect.maxY {
                canvas.text(line, at: CGPoint(x: rect.minX, y: cursor), details)
                cursor += 16
            }
            if let block = phraseBlock(coach), cursor - 7 <= rect.maxY {
                drawPhraseBar(canvas, current: block, left: rect.minX, top: cursor - 11, width: rect.width)
                cursor += 9
            }
            if cursor + 14 <= rect.maxY {
                drawStems(canvas, coach, at: CGPoint(x: rect.minX, y: cursor), width: rect.width)
            }
            return
        }
        if cursor <= rect.maxY {
            canvas.text("Phrase / stems unavailable", at: CGPoint(x: rect.minX, y: cursor), details)
            cursor += 17
        }
        if cursor + 17 <= rect.maxY, deck.title != nil, let artist = deck.artist {
            canvas.text(artist, at: CGPoint(x: rect.minX, y: cursor), details)
            cursor += 17
        }
        if cursor <= rect.maxY {
            let bpm = tempo(deck.bpm).map { String(format: "%.1f BPM", $0) }
            let key = deck.key.flatMap { camelotKey($0) == nil ? nil : "KEY \($0)" }
            let tags = [bpm, key].compactMap { $0 }.joined(separator: " · ")
            canvas.text(tags.isEmpty ? status(deck) : tags, at: CGPoint(x: rect.minX, y: cursor), details)
        }
    }

    private static func drawStems(_ canvas: Canvas, _ coach: DeckCoach, at point: CGPoint, width: CGFloat) {
        let stemWidth = width / 4
        let volumes = [
            stemLevel(coach.drums), stemLevel(coach.bass), stemLevel(coach.harmonic), stemLevel(coach.vocals)
        ]
        if volumes.allSatisfy({ $0 == nil }) {
            let style = TextStyle(size: 11, color: Palette.dim, maxWidth: width)
            canvas.text("Stem levels unavailable", at: point, style)
            return
        }
        let style = TextStyle(size: 9, bold: true, color: Palette.dim, maxWidth: stemWidth - 2)
        for (index, name) in ["DRUMS", "BASS", "HARM", "VOX"].enumerated() {
            let stemX = point.x + CGFloat(index) * stemWidth
            canvas.text(name, at: CGPoint(x: stemX, y: point.y), style)
            guard let volume = volumes[index] else {
                canvas.text("–", at: CGPoint(x: stemX, y: point.y + 12), style)
                continue
            }
            let track = CGRect(x: stemX, y: point.y + 5, width: stemWidth - 4, height: 5)
            canvas.fill(track, Palette.surface)
            if volume > 0 {
                let fill = CGRect(x: stemX, y: track.minY, width: track.width * volume, height: track.height)
                canvas.fill(fill, Palette.key)
            }
        }
    }
}

// MARK: - Lists

extension RigPageContent {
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
            let lines = canvas.wrap(message, style, maxWidth: width, maxLines: 4)
            bottom -= 18 + CGFloat(max(0, lines.count - 1)) * 14
            for (index, line) in lines.enumerated() {
                canvas.text(line, at: CGPoint(x: left, y: bottom + 12 + CGFloat(index) * 14), style)
            }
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
