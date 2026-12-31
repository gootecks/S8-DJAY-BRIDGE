import CoreGraphics
import Foundation

/// Draws one rig page: a top page strip, the page body in `layout.main` and a compact `layout.footer`.
public enum RigPageRenderer {
    static let stripHeight = RigPageLayout.stripHeight

    public static func render(_ input: RigPageInput) -> Bitmap {
        let canvas = Canvas()
        let background = input.layout.showBackground.flatMap { DeckWaveform.parseHex($0) } ?? Palette.background
        canvas.fill(CGRect(x: 0, y: 0, width: Metrics.width, height: Metrics.height), background)
        let accent = DeckWaveform.parseHex(input.layout.accent) ?? Palette.accent
        if let speed = input.replaySpeed {
            let style = TextStyle(size: 16, bold: true, color: Palette.amber)
            canvas.text("REPLAY  \(speed)×  ·  PRIVATE PREVIEW", at: CGPoint(x: 12, y: 24), style)
        } else {
            drawStrip(canvas, current: input.page, accent: accent)
        }
        if input.page == .deck, let card = input.practice {
            drawPractice(canvas, card, deck: input.deck)
            return canvas.bitmap
        }
        let main = input.layout.main
        clipped(canvas, main) {
            switch input.page {
            case .deck: drawDeck(canvas, input, in: main, accent: accent)
            case .coach: RigPageContent.drawCoach(canvas, input, in: main)
            case .browser: RigPageContent.drawList(canvas, labeledBrowser(input), in: main, accent: accent)
            case .upNext, .requests, .parkingLot, .nextUp:
                RigPageContent.drawList(canvas, input.list, in: main, accent: accent)
            case .audience: RigAudiencePage.draw(canvas, input.audience, in: main)
            }
        }
        if input.page != .audience, input.layout.footerModule != .hidden {
            clipped(canvas, input.layout.footer) {
                if input.layout.footerModule == .status {
                    drawStatusFooter(canvas, input.deck, in: input.layout.footer, mixFocus: input.page == .coach)
                } else {
                    let physicalPartner = input.page == .coach ? input.physicalPartner : input.partner
                    drawPartnerFooter(canvas, physicalPartner, in: input.layout.footer)
                }
            }
        }
        return canvas.bitmap
    }

    /// Reserve transport space even for a performing layout with no footer.
    private static func drawPractice(_ canvas: Canvas, _ card: PracticeCard, deck: DeckSnapshot) {
        let label = TextStyle(size: 14, bold: true, color: Palette.amber, maxWidth: 456)
        canvas.text("PRIVATE  ·  \(card.title.uppercased())", at: CGPoint(x: 12, y: 56), label)
        for (index, line) in card.lines.enumerated() {
            let style = TextStyle(size: 18, bold: index < 2, color: Palette.text, maxWidth: 456)
            canvas.text(line, at: CGPoint(x: 12, y: 86 + CGFloat(index) * 29), style)
        }
        let detail = deck.notice ?? deck.title ?? deck.artist ?? "No track data"
        let style = TextStyle(size: 13, color: deck.notice == nil ? Palette.dim : Palette.amber, maxWidth: 456)
        canvas.text(detail, at: CGPoint(x: 12, y: 207), style)
        drawStatusFooter(canvas, deck, in: RigPageLayout.standard.footer, mixFocus: false)
    }

    private static func clipped(_ canvas: Canvas, _ rect: CGRect, _ body: () -> Void) {
        canvas.context.saveGState()
        canvas.context.clip(to: rect)
        body()
        canvas.context.restoreGState()
    }

    private static func drawStrip(_ canvas: Canvas, current: RigPage, accent: RGB) {
        let slot = CGFloat(Metrics.width) / CGFloat(RigPage.cycle.count)
        for (index, standardPage) in RigPage.cycle.enumerated() {
            let page = current == .nextUp && standardPage == .audience ? .nextUp : standardPage
            let rect = CGRect(x: CGFloat(index) * slot + 2, y: 3, width: slot - 4, height: stripHeight - 8)
            let selected = page == current
            if selected {
                canvas.fill(rect, accent, radius: 5)
            }
            let style = TextStyle(
                size: 10, bold: true, color: selected ? Palette.onAccent : Palette.dim, align: .center,
                maxWidth: rect.width - 4
            )
            canvas.text(page.title, at: CGPoint(x: rect.midX, y: rect.midY + 4), style)
        }
        canvas.fill(CGRect(x: 0, y: stripHeight - 1, width: CGFloat(Metrics.width), height: 1), Palette.surface)
    }

    private static func labeledBrowser(_ input: RigPageInput) -> RigList {
        let label = "\(RigPageContent.deckName(input.deck.deck)) · Browse only"
        guard let list = input.list else {
            return RigList(source: label, rows: [], selection: nil, message: "No list available")
        }
        return RigList(
            source: "\(label) · \(list.source)", rows: list.rows, selection: list.selection,
            message: list.message, recovery: list.recovery
        )
    }

    private static func drawDeck(_ canvas: Canvas, _ input: RigPageInput, in rect: CGRect, accent: RGB) {
        guard input.layout.deckMode == .waveform, let image = input.waveform?.render().cgImage else {
            RigPageDeck.draw(canvas, input.deck, in: rect, accent: accent)
            return
        }
        let scale = min(rect.width / CGFloat(image.width), rect.height / CGFloat(image.height))
        let width = CGFloat(image.width) * scale
        let height = CGFloat(image.height) * scale
        // CGImage's Y direction is opposite to Canvas's top-left coordinates.
        canvas.context.translateBy(x: rect.midX - width / 2, y: rect.midY + height / 2)
        canvas.context.scaleBy(x: 1, y: -1)
        canvas.context.interpolationQuality = .medium
        canvas.context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    }

    private static func drawStatusFooter(_ canvas: Canvas, _ deck: DeckSnapshot, in rect: CGRect, mixFocus: Bool) {
        canvas.fill(rect, Palette.surface, radius: 6)
        let left = rect.minX + 8
        let loaded = RigPageContent.isLoaded(deck)
        let timing = RigPageContent.timing(deck)
        let twoLines = rect.height >= 40
        let baseline = twoLines ? rect.minY + 17 : rect.midY + 5
        let label = mixFocus ? "MIX FOCUS \(RigPageContent.letter(deck.deck))" : RigPageContent.deckName(deck.deck)
        let state = loaded ? RigPageContent.status(deck) : "NO TRACK"
        let labelStyle = TextStyle(size: 11, bold: true, color: Palette.amber)
        let stateColor = deck.playing ? Palette.key : Palette.text
        let stateStyle = TextStyle(size: 11, bold: true, color: stateColor, align: .right)
        let timeStyle = TextStyle(size: 12, color: timing.ending ? Palette.amber : Palette.dim, align: .center)
        canvas.text(label, at: CGPoint(x: left, y: baseline), labelStyle)
        canvas.text(state, at: CGPoint(x: rect.maxX - 8, y: baseline), stateStyle)
        guard loaded else { return }
        if twoLines {
            canvas.text(timing.text, at: CGPoint(x: rect.midX, y: rect.minY + 35), timeStyle)
        } else {
            let timeLeft = left + canvas.measure(label, labelStyle) + 8
            let timeRight = rect.maxX - 16 - canvas.measure(state, stateStyle)
            if canvas.measure(timing.text, timeStyle) <= timeRight - timeLeft {
                canvas.text(timing.text, at: CGPoint(x: (timeLeft + timeRight) / 2, y: baseline), timeStyle)
            }
        }
    }

    private static func drawPartnerFooter(_ canvas: Canvas, _ partner: DeckSnapshot?, in rect: CGRect) {
        canvas.fill(rect, Palette.surface, radius: 6)
        let left = rect.minX + 8
        let right = rect.maxX - 8
        let width = right - left
        let label = TextStyle(size: 11, bold: true, color: Palette.amber, maxWidth: width)
        let twoLines = rect.height >= 40
        let baseline = twoLines ? rect.minY + 17 : rect.midY + 5
        guard let partner else {
            canvas.text("S8 PARTNER · No data", at: CGPoint(x: left, y: baseline), label)
            return
        }

        let name = "S8 PARTNER \(RigPageContent.letter(partner.deck))"
        let labelWidth = canvas.measure(name, label)
        canvas.text(name, at: CGPoint(x: left, y: baseline), label)

        let loaded = RigPageContent.isLoaded(partner)
        let stacked = rect.width < 260 && rect.height >= 76
        let title = loaded ? (partner.title ?? partner.artist ?? "Unknown title") : (partner.notice ?? "No track data")
        let timing = RigPageContent.timing(partner)
        let state = RigPageContent.status(partner)
        let stateStyle = TextStyle(
            size: 11, bold: true, color: partner.playing ? Palette.key : Palette.dim, align: .right
        )
        let stateAndTime = "\(timing.text)  \(state)"
        let timeInLine = !twoLines && canvas.measure(stateAndTime, stateStyle) + labelWidth + 80 <= width
        let trailing = timeInLine ? stateAndTime : state
        let stateWidth = loaded && !stacked ? canvas.measure(trailing, stateStyle) + 8 : 0
        let titleOnSecondLine = stacked || (!loaded && twoLines)
        let titleX = titleOnSecondLine ? left : left + labelWidth + 8
        let titleWidth = right - titleX - stateWidth
        if titleWidth > 0 {
            let titleStyle = TextStyle(
                size: 13, bold: loaded, color: loaded ? Palette.text : Palette.dim, maxWidth: titleWidth
            )
            canvas.text(title, at: CGPoint(x: titleX, y: baseline + (titleOnSecondLine ? 19 : 0)), titleStyle)
        }
        guard loaded else { return }
        if stacked || stateWidth + labelWidth <= width {
            canvas.text(trailing, at: CGPoint(x: right, y: baseline + (stacked ? 37 : 0)), stateStyle)
        }
        if twoLines {
            let timeColor = timing.ending || partner.loopActive == true ? Palette.amber : Palette.dim
            let timeStyle = TextStyle(size: 13, bold: true, color: timeColor, maxWidth: width)
            canvas.text(timing.text, at: CGPoint(x: left, y: baseline + (stacked ? 53 : 19)), timeStyle)
        }
    }
}

enum RigPageDeck {
    static func draw(_ canvas: Canvas, _ deck: DeckSnapshot, in rect: CGRect, accent: RGB) {
        let left = rect.minX + 8
        let width = rect.width - 16
        let label = TextStyle(size: 12, bold: true, color: Palette.amber)
        canvas.text(RigPageContent.deckName(deck.deck), at: CGPoint(x: left, y: rect.minY + 17), label)
        guard RigPageContent.isLoaded(deck) else {
            drawEmpty(canvas, deck, in: rect, width: width)
            return
        }
        let state = TextStyle(size: 12, bold: true, color: deck.playing ? Palette.key : Palette.dim, align: .right)
        canvas.text(RigPageContent.status(deck), at: CGPoint(x: rect.maxX - 8, y: rect.minY + 17), state)
        var top = rect.minY + 24
        let titleStyle = TextStyle(size: 22, bold: true, color: Palette.text, maxWidth: width)
        let lines = canvas.wrap(
            deck.title ?? "Unknown title", titleStyle, maxWidth: width, maxLines: rect.maxY - top >= 150 ? 2 : 1
        )
        for line in lines {
            canvas.text(line, at: CGPoint(x: left, y: top + 20), titleStyle)
            top += 26
        }
        if let artist = deck.artist {
            let style = TextStyle(size: 15, color: Palette.dim, maxWidth: width)
            canvas.text(artist, at: CGPoint(x: left, y: top + 14), style)
            top += 22
        }
        top += 4
        let rest = CGRect(x: left, y: top, width: width, height: max(0, rect.maxY - top))
        drawProgress(canvas, deck, in: rest, accent: accent)
        drawStats(canvas, deck, in: rest)
    }

    private static func drawEmpty(_ canvas: Canvas, _ deck: DeckSnapshot, in rect: CGRect, width: CGFloat) {
        let style = TextStyle(size: 18, bold: true, color: Palette.dim, align: .center, maxWidth: width)
        let fallback = "No track on \(RigPageContent.deckName(deck.deck).lowercased())"
        let lines = canvas.wrap(deck.notice ?? fallback, style, maxWidth: width, maxLines: 3)
        for (index, line) in lines.enumerated() {
            canvas.text(line, at: CGPoint(x: rect.midX, y: rect.midY + CGFloat(index) * 24), style)
        }
    }

    /// Honest progress: only drawn when both a position and a positive duration are known.
    private static func drawProgress(_ canvas: Canvas, _ deck: DeckSnapshot, in rect: CGRect, accent: RGB) {
        guard rect.height >= 44 else { return }
        guard let position = deck.position, let total = deck.totalDuration, total > 0 else {
            let style = TextStyle(size: 13, bold: true, color: Palette.faint)
            canvas.text("Progress unavailable", at: CGPoint(x: rect.minX, y: rect.minY + 14), style)
            return
        }
        let bar = CGRect(x: rect.minX, y: rect.minY + 2, width: rect.width, height: 10)
        canvas.fill(bar, Palette.surface, radius: 4)
        let fraction = CGFloat(min(1, max(0, position / total)))
        if fraction > 0 {
            let filled = CGRect(x: bar.minX, y: bar.minY, width: max(4, bar.width * fraction), height: 10)
            canvas.fill(filled, accent, radius: 4)
        }
        let canPlaceCues = deck.duration == total && (0 ... total).contains(position)
        let markers = bar.insetBy(dx: 0, dy: -4)
        if canPlaceCues, RigCueMarkers.draw(canvas, deck.cues, total: total, in: markers) {
            let playhead = min(bar.maxX - 2, max(bar.minX, bar.minX + bar.width * fraction - 1))
            canvas.fill(CGRect(x: playhead, y: bar.minY, width: 2, height: bar.height), Palette.text)
        }
        let remaining = deck.remaining ?? max(0, total - position)
        let time = TextStyle(size: 16, bold: true, color: Palette.text)
        canvas.text(DeckTime.format(position), at: CGPoint(x: rect.minX, y: bar.maxY + 20), time)
        var right = time
        right.align = .right
        canvas.text(DeckTime.format(remaining, negative: true), at: CGPoint(x: rect.maxX, y: bar.maxY + 20), right)
    }

    private struct Stat {
        let label: String
        let value: String?
        let color: RGB
    }

    private static func drawStats(_ canvas: Canvas, _ deck: DeckSnapshot, in rect: CGRect) {
        let top = rect.minY + 42
        guard rect.maxY - top >= 36 else { return }
        let stats = [
            Stat(label: "BPM", value: deck.bpm, color: Palette.text),
            Stat(label: "KEY", value: deck.key, color: Palette.key)
        ]
        for (index, stat) in stats.enumerated() {
            let left = rect.minX + CGFloat(index) * 116
            let caption = TextStyle(size: 10, bold: true, color: Palette.dim)
            canvas.text(stat.label, at: CGPoint(x: left, y: top + 8), caption)
            let color = stat.value == nil ? Palette.faint : stat.color
            let value = TextStyle(size: 22, bold: true, color: color, maxWidth: 110)
            canvas.text(stat.value ?? "\u{2013}", at: CGPoint(x: left, y: top + 32), value)
        }
    }
}
