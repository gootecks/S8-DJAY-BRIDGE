import CoreGraphics

/// The private operator card shares the panel renderer, never the Audience output renderer.
enum RigAudiencePage {
    static func draw(_ canvas: Canvas, _ status: RigAudienceStatus?, in rect: CGRect) {
        let grid = Grid(in: rect)
        canvas.fill(rect, Palette.surface, radius: 6)
        drawStatus(canvas, status, grid)
        if let status {
            drawLayers(canvas, status, grid)
            drawButtons(canvas, status, grid)
        }
        grid.text(
            canvas, "5 Prev · 6 Browse · 7 Up Next · 8 Next", row: 9, color: Palette.dim,
            align: grid.isCompact ? .center : .left
        )
        grid.text(
            canvas, "1/4 NI", row: grid.isCompact ? 8 : 9, color: Palette.dim,
            align: grid.isCompact ? .center : .right
        )
    }

    private static func drawStatus(_ canvas: Canvas, _ status: RigAudienceStatus?, _ grid: Grid) {
        let locked = status.map { $0.locked ? "ON" : "OFF" } ?? "?"
        let lock = grid.isCompact ? "LOCK" : "PERFORMANCE LOCK"
        grid.text(canvas, "PRIVATE OUTPUT", row: 0, color: Palette.dim)
        grid.text(
            canvas, "\(lock) \(locked)", row: 0, color: status?.locked == true ? Palette.amber : Palette.text,
            align: .right
        )
        let destination = status?.destination ?? "Unknown"
        let output = grid.isCompact ? "OUT" : "DESTINATION"
        grid.text(canvas, "\(output) · \(destination)", row: 1)
        let armed = status.map { $0.armed ? "ARMED" : "DISARMED" } ?? "ARM ?"
        let cut = status.map { $0.cut ? "CUT ON" : "CUT OFF" } ?? "CUT ?"
        grid.text(canvas, "\(armed) · \(cut)", row: 2, color: status?.cut == true ? Palette.amber : Palette.text)
        if let status, !status.overrides.isSuperset(of: .encoders) {
            grid.text(canvas, "CW ON · CCW OFF", row: 2, color: Palette.dim, align: .right)
        }
        drawNotice(canvas, status?.guidance ?? "Audience status unavailable", grid)
    }

    private static func drawNotice(_ canvas: Canvas, _ notice: String, _ grid: Grid) {
        let style = TextStyle(size: grid.size, bold: true, color: Palette.amber)
        canvas.fill(grid.band(from: 3, rows: 2), Palette.background, radius: 4)
        if canvas.measure(notice, style) <= grid.textWidth {
            grid.text(canvas, notice, row: 3.5, color: Palette.amber)
        } else {
            for (index, line) in canvas.wrap(notice, style, maxWidth: grid.textWidth, maxLines: 2).enumerated() {
                grid.text(canvas, line, row: 3 + CGFloat(index), color: Palette.amber)
            }
        }
    }

    private static func drawLayers(_ canvas: Canvas, _ status: RigAudienceStatus, _ grid: Grid) {
        func drawLayer(
            _ name: String,
            row: CGFloat,
            state: RigAudienceStatus.LayerState,
            control: RigAudienceStatus.Overrides
        ) {
            let label = status.overrides.contains(control) ? "\(name) · Custom" : name
            let color: RGB = switch state {
            case .off: Palette.dim
            case .hidden: Palette.amber
            case .visible: Palette.text
            }
            grid.text(canvas, label, row: row)
            grid.text(canvas, state.rawValue, row: row, color: color, align: .right)
        }
        drawLayer("E1 Visual", row: 5, state: status.visual, control: .visual)
        drawLayer("E2 Countdown", row: 6, state: status.countdown, control: .countdown)
        drawLayer("E3 Now Playing", row: 7, state: status.nowPlaying, control: .nowPlaying)
    }

    private static func drawButtons(_ canvas: Canvas, _ status: RigAudienceStatus, _ grid: Grid) {
        let arm = status.overrides.contains(.arm) ? "Custom" : (status.armed ? "Close / Stop" : "Arm in black")
        let customCut = status.overrides.contains(.cut)
        let cut = customCut ? "Custom" : (status.cut ? "Resume" : "Blackout")
        grid.text(canvas, "2 \(arm)", row: 8)
        grid.text(canvas, "3 \(cut)", row: 8, color: customCut ? Palette.text : Palette.amber, align: .right)
    }

    private struct Grid {
        let rect: CGRect
        let step: CGFloat
        let size: CGFloat

        init(in rect: CGRect) {
            self.rect = rect
            step = rect.height / 10
            size = min(16, step * 0.88, (rect.width - 16) / 21)
        }

        var isCompact: Bool {
            rect.width < 300
        }

        var textWidth: CGFloat {
            rect.width - 16
        }

        func band(from row: CGFloat, rows: CGFloat) -> CGRect {
            CGRect(x: rect.minX + 4, y: rect.minY + row * step, width: rect.width - 8, height: rows * step)
        }

        func text(
            _ canvas: Canvas,
            _ label: String,
            row: CGFloat,
            color: RGB = Palette.text,
            align: TextAlign = .left
        ) {
            let textX = switch align {
            case .left: rect.minX + 8
            case .center: rect.midX
            case .right: rect.maxX - 8
            }
            let textY = rect.minY + (row + 0.79) * step
            let style = TextStyle(size: size, bold: true, color: color, align: align, maxWidth: textWidth)
            canvas.text(label, at: CGPoint(x: textX, y: textY), style)
        }
    }
}
