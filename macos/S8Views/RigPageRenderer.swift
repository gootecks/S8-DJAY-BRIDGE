import CoreGraphics
import Foundation

/// Draws one rig page: a top page strip, the page body in `layout.main` and a compact `layout.footer`.
public enum RigPageRenderer {
    static let stripHeight: CGFloat = 34

    public static func render(_ input: RigPageInput) -> Bitmap {
        let canvas = Canvas()
        canvas.fill(CGRect(x: 0, y: 0, width: Metrics.width, height: Metrics.height), Palette.background)
        let accent = DeckWaveform.parseHex(input.layout.accent) ?? Palette.accent
        drawStrip(canvas, current: input.page, accent: accent)
        let main = input.layout.main
        clipped(canvas, main) {
            switch input.page {
            case .deck: RigPageDeck.draw(canvas, input.deck, in: main, accent: accent)
            case .coach: RigPageContent.drawCoach(canvas, input.deck, input.partner, in: main)
            case .browser, .upNext, .requests, .parkingLot, .nextUp:
                RigPageContent.drawList(canvas, input.list, in: main, accent: accent)
            }
        }
        clipped(canvas, input.layout.footer) {
            drawFooter(canvas, input.partner, in: input.layout.footer)
        }
        return canvas.bitmap
    }

    private static func clipped(_ canvas: Canvas, _ rect: CGRect, _ body: () -> Void) {
        canvas.context.saveGState()
        canvas.context.clip(to: rect)
        body()
        canvas.context.restoreGState()
    }

    private static func drawStrip(_ canvas: Canvas, current: RigPage, accent: RGB) {
        let pages = RigPage.allCases
        let slot = CGFloat(Metrics.width) / CGFloat(pages.count)
        for (index, page) in pages.enumerated() {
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

    private static func drawFooter(_ canvas: Canvas, _ partner: DeckSnapshot?, in rect: CGRect) {
        canvas.fill(rect, Palette.surface, radius: 6)
        let left = rect.minX + 8
        guard let partner else {
            let style = TextStyle(size: 13, bold: true, color: Palette.faint)
            canvas.text("Partner deck: no data", at: CGPoint(x: left, y: rect.midY + 5), style)
            return
        }
        let twoLines = rect.height >= 40
        let baseline = twoLines ? rect.minY + 17 : rect.midY + 5
        let label = TextStyle(size: 11, bold: true, color: Palette.amber)
        canvas.text(RigPageContent.deckName(partner.deck), at: CGPoint(x: left, y: baseline), label)
        let loaded = RigPageContent.isLoaded(partner)
        let timing = RigPageContent.timing(partner)
        let state = loaded ? RigPageContent.status(partner) : "NO TRACK"
        let stateStyle = TextStyle(
            size: 11, bold: true, color: partner.playing ? Palette.key : Palette.dim, align: .right
        )
        let right = twoLines ? state : "\(timing.text)  \(state)"
        canvas.text(right, at: CGPoint(x: rect.maxX - 8, y: baseline), stateStyle)
        let room = rect.width - 16 - canvas.measure(right, stateStyle) - 62
        let title = partner.title ?? (loaded ? "Unknown title" : "")
        let titleStyle = TextStyle(size: 13, bold: true, color: Palette.text, maxWidth: max(0, room))
        canvas.text(title, at: CGPoint(x: left + 58, y: baseline), titleStyle)
        guard twoLines, loaded else { return }
        let timeColor = timing.ending ? Palette.amber : (timing.known ? Palette.text : Palette.faint)
        let timeStyle = TextStyle(size: 13, bold: true, color: timeColor, maxWidth: rect.width / 2)
        canvas.text(timing.text, at: CGPoint(x: left, y: rect.minY + 36), timeStyle)
        let tags = [partner.bpm.map { "\($0) BPM" } ?? "BPM ?", partner.key ?? "KEY ?"].joined(separator: "  ")
        let tagStyle = TextStyle(size: 12, bold: true, color: Palette.dim, align: .right, maxWidth: rect.width / 2 - 8)
        canvas.text(tags, at: CGPoint(x: rect.maxX - 8, y: rect.minY + 36), tagStyle)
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
