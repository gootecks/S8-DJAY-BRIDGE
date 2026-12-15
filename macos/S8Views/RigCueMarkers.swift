import CoreGraphics

/// Saved library cues on the Rig V2 deck timelines, independent of waveform proof.
enum RigCueMarkers {
    @discardableResult
    static func draw(
        _ canvas: Canvas, _ cues: [DeckSnapshot.Cue], total: Double, in lane: CGRect, viewport: Range<Double>? = nil
    ) -> Bool {
        guard !cues.isEmpty, total.isFinite, total > 0 else { return false }
        let start = viewport?.lowerBound ?? 0
        let end = viewport?.upperBound ?? total
        let first = max(0, start)
        let last = min(total, end)
        var drawn = false
        for cue in cues where cue.time >= first && cue.time <= last {
            let fraction = (cue.time - start) / (end - start)
            let anchor = (lane.minX + lane.width * fraction).rounded()
            drawFlag(canvas, at: anchor, in: lane, color: cue.color.flatMap(exactColor))
            drawn = true
        }
        return drawn
    }

    private static func drawFlag(_ canvas: Canvas, at anchor: CGFloat, in lane: CGRect, color: RGB?) {
        let width: CGFloat = color == nil ? 9 : 12
        let left = min(max(lane.minX, anchor - width / 2), lane.maxX - width).rounded()
        let head = CGRect(x: left, y: lane.minY, width: width, height: 9)
        let stem = min(max(lane.minX + 2, anchor), lane.maxX - 2)
        let height = min(18, lane.height) - head.height
        canvas.fill(CGRect(x: stem - 2, y: head.maxY, width: 4, height: height), Palette.background)
        canvas.fill(CGRect(x: stem - 1, y: head.maxY, width: 2, height: height), color ?? Palette.dim)
        // A keyline keeps even the darkest exact colours legible over progress and waveform pixels.
        canvas.fill(head, color == nil ? Palette.dim : Palette.text)
        canvas.fill(head.insetBy(dx: 2, dy: 2), color ?? Palette.background)
    }

    private static func exactColor(_ text: String) -> RGB? {
        let digits = text.hasPrefix("#") ? text.dropFirst() : text[...]
        guard digits.utf8.count == 6, digits.unicodeScalars.allSatisfy(\.properties.isASCIIHexDigit),
              let value = UInt32(digits, radix: 16) else { return nil }
        return RGB(UInt8(value >> 16 & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF))
    }
}
