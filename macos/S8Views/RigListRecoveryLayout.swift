import CoreGraphics

/// Leaves room for a list row before allocating the remaining space to the refusal and its next step.
struct RigListRecoveryLayout {
    let sourceBaseline: CGFloat
    let rows: CGRect
    let rowStep: CGFloat
    let reasonLines: [String]
    let reasonStyle: TextStyle
    let instructionLines: [String]
    let instructionStyle: TextStyle
    let block: CGRect
    private let reasonStep: CGFloat
    private let instructionStep: CGFloat
    private let padding: CGFloat

    private struct Instruction {
        let lines: [String]
        let style: TextStyle
        let step: CGFloat
    }

    init(_ canvas: Canvas, instruction: String, reason: String?, hasRows: Bool, in rect: CGRect) {
        let compact = rect.height < 140
        let top = rect.minY + (compact ? 16 : 22)
        let rowStep: CGFloat = compact ? 19 : RigPageContent.rowHeight
        let content = rect.insetBy(dx: 8, dy: 0)
        let padding: CGFloat = compact ? 3 : 6
        let reasonStep: CGFloat = compact ? 13 : 15
        let reasonStyle = TextStyle(size: compact ? 11 : 12, bold: true, color: Palette.amber, maxWidth: content.width)
        let reasonLines = canvas.wrap(reason ?? "", reasonStyle, maxWidth: content.width, maxLines: 2)
        let reasonHeight = reasonStep * CGFloat(reasonLines.count)
        let gap: CGFloat = reasonLines.isEmpty ? 0 : 3
        let bottom = content.maxY - 2
        let available = bottom - top - (hasRows ? rowStep : 0) - reasonHeight - gap - 2 * padding
        let width = content.width - 2 * padding
        let instructionText = Self.fit(canvas, instruction, width: width, height: available, compact: compact)
        let blockHeight = instructionText.step * CGFloat(instructionText.lines.count) + 2 * padding
        let block = CGRect(x: content.minX, y: bottom - blockHeight, width: content.width, height: blockHeight)
        sourceBaseline = rect.minY + (compact ? 12 : 15)
        rows = CGRect(x: content.minX, y: top, width: content.width, height: block.minY - gap - reasonHeight - top)
        self.rowStep = rowStep
        self.reasonLines = reasonLines
        self.reasonStyle = reasonStyle
        self.reasonStep = reasonStep
        instructionLines = instructionText.lines
        instructionStyle = instructionText.style
        instructionStep = instructionText.step
        self.block = block
        self.padding = padding
    }

    private static func fit(
        _ canvas: Canvas, _ text: String, width: CGFloat, height: CGFloat, compact: Bool
    ) -> Instruction {
        let leading: CGFloat = compact ? 2 : 4
        for size in stride(from: 24, through: 8, by: -2) {
            let style = TextStyle(size: CGFloat(size), bold: true, color: Palette.onAccent, maxWidth: width)
            let step = style.size + leading
            let maxLines = Int(height / step)
            guard maxLines > 0 else { continue }
            let lines = canvas.wrap(text, style, maxWidth: width, maxLines: maxLines)
            // Canvas.wrap leaves overflow on the last line; reject that size rather than ellipsize the instruction.
            if lines.allSatisfy({ canvas.measure($0, style) <= width }) {
                return Instruction(lines: lines, style: style, step: step)
            }
        }
        // Arbitrary list copy can exceed the space; contain it without covering the selected row or footer.
        let style = TextStyle(size: 8, bold: true, color: Palette.onAccent, maxWidth: width)
        let step = style.size + leading
        let maxLines = max(0, Int(height / step))
        let lines = maxLines == 0 ? [] : canvas.wrap(text, style, maxWidth: width, maxLines: maxLines)
        return Instruction(lines: lines, style: style, step: step)
    }

    func draw(on canvas: Canvas) {
        for (index, line) in reasonLines.enumerated() {
            let baseline = rows.maxY + reasonStyle.size + CGFloat(index) * reasonStep
            canvas.text(line, at: CGPoint(x: rows.minX, y: baseline), reasonStyle)
        }
        canvas.fill(block, Palette.amber, radius: 5)
        for (index, line) in instructionLines.enumerated() {
            let baseline = block.minY + padding + instructionStyle.size + CGFloat(index) * instructionStep
            canvas.text(line, at: CGPoint(x: block.minX + padding, y: baseline), instructionStyle)
        }
    }
}

extension RigPageContent {
    static func firstVisible(count: Int, visible: Int, selected: Int?) -> Int {
        guard let selected, selected >= visible else { return 0 }
        return min(selected - visible + 1, max(0, count - visible))
    }

    static func drawRows(_ canvas: Canvas, _ list: RigList, in rect: CGRect, rowStep: CGFloat, accent: RGB) {
        let visible = max(1, Int(rect.height / rowStep))
        let selected = list.selection.flatMap { list.rows.indices.contains($0) ? $0 : nil }
        let first = firstVisible(count: list.rows.count, visible: visible, selected: selected)
        for (offset, row) in list.rows[first...].prefix(visible).enumerated() {
            let frame = CGRect(
                x: rect.minX, y: rect.minY + CGFloat(offset) * rowStep, width: rect.width, height: rowStep - 2
            )
            drawRow(canvas, row, in: frame, selected: first + offset == selected, accent: accent)
        }
    }

    private static func drawRow(_ canvas: Canvas, _ row: RigListRow, in rect: CGRect, selected: Bool, accent: RGB) {
        if selected {
            canvas.fill(rect, Palette.selection, radius: 4)
            canvas.fill(CGRect(x: rect.minX, y: rect.minY + 3, width: 3, height: rect.height - 6), accent)
        }
        let compact = rect.height < rowHeight - 2
        let title = TextStyle(size: compact ? 13 : 15, bold: true, color: Palette.text, maxWidth: rect.width - 14)
        canvas.text(row.title, at: CGPoint(x: rect.minX + 8, y: rect.minY + (compact ? 12 : 14)), title)
        guard !compact, !row.subtitle.isEmpty else { return }
        let subtitle = TextStyle(
            size: 11, color: selected ? Palette.selectionDim : Palette.dim, maxWidth: rect.width - 14
        )
        canvas.text(row.subtitle, at: CGPoint(x: rect.minX + 8, y: rect.minY + 28), subtitle)
    }
}
