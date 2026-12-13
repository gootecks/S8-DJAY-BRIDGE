import CoreGraphics

package enum WaveformPanel {
    private static let tint = RGB(47, 210, 198)
    private static let detail = CGRect(x: 12, y: 86, width: 456, height: 105)
    private static let overview = CGRect(x: 12, y: 212, width: 456, height: 37)

    package static func render(_ snapshot: WaveformSnapshot, tiles: [WaveformTile], zoomSeconds: Double) -> Bitmap {
        let canvas = Canvas()
        canvas.fill(CGRect(x: 0, y: 0, width: Metrics.width, height: Metrics.height), Palette.background)
        drawHeader(canvas, snapshot)
        drawLane(canvas, detail)
        drawLane(canvas, overview)

        let viewport = snapshot.viewport(seconds: zoomSeconds)
        var overviewTile: WaveformTile?
        var detailTile: (WaveformTile, WaveformTile.Zoom)?
        var bestResolution = Double.infinity
        for tile in tiles where snapshot.matches(tile) {
            if overviewTile == nil {
                overviewTile = tile
            }
            guard let viewport, let zoom = tile.zoom(in: viewport), let rate = tile.sampleRate else { continue }
            let resolution = Double(zoom.strideFrames) / Double(rate)
            guard resolution < bestResolution else { continue }
            detailTile = (tile, zoom)
            bestResolution = resolution
        }

        let overviewLabel = overviewTile == nil ? "TRACK PROGRESS" : "TRACK OVERVIEW"
        drawCaption(canvas, overviewLabel, y: 206)
        if let tile = overviewTile {
            drawOverview(canvas, tile)
            if let (tile, zoom) = detailTile, let viewport {
                drawDetail(canvas, tile, zoom, viewport: viewport)
                let seconds = viewport.upperBound - viewport.lowerBound
                let label = seconds.formatted(.number.precision(.fractionLength(0 ... 2)))
                drawCaption(canvas, "DETAIL  ·  \(label) s", y: 81)
            } else {
                centerLabel(canvas, "Zoom range not in tile", y: detail.midY + 6)
            }
        } else {
            centerLabel(canvas, snapshot.fallback, y: detail.midY + 6)
        }

        if let total = snapshot.total, let ratio = snapshot.progress {
            drawProgress(canvas, ratio: ratio, progressOnly: overviewTile == nil)
            drawMinuteTicks(canvas, total: total)
        } else {
            centerLabel(canvas, "Progress unknown", y: overview.midY + 5)
        }
        return canvas.bitmap
    }

    private static func drawHeader(_ canvas: Canvas, _ snapshot: WaveformSnapshot) {
        canvas.fill(CGRect(x: 12, y: 12, width: 56, height: 57), Palette.surface, radius: 5)
        canvas.text(snapshot.letter, at: CGPoint(x: 40, y: 57),
                    TextStyle(size: 46, bold: true, color: tint, align: .center))
        canvas.text(DeckTime.format(snapshot.elapsed), at: CGPoint(x: 82, y: 57),
                    TextStyle(size: 44, bold: true, color: Palette.text, maxWidth: 228))
        canvas.text(snapshot.state.rawValue.uppercased(), at: CGPoint(x: 468, y: 31),
                    TextStyle(size: 16, bold: true, color: Palette.amber, align: .right))
        let total = snapshot.total.map { "OF \(DeckTime.format($0))" } ?? "DURATION UNKNOWN"
        canvas.text(total, at: CGPoint(x: 468, y: 55),
                    TextStyle(size: 13, color: Palette.dim, align: .right, maxWidth: 155))
    }

    private static func drawLane(_ canvas: Canvas, _ rect: CGRect) {
        canvas.fill(rect, Palette.surface)
    }

    private static func drawOverview(_ canvas: Canvas, _ tile: WaveformTile) {
        guard let peaks = tile.overview, let frames = tile.frameCount else { return }
        let scale = overview.width / CGFloat(frames)
        for (column, peak) in peaks.enumerated() {
            guard let peak else { continue }
            let begin = CGFloat(overviewBoundary(column, frames: frames)) * scale
            let end = CGFloat(overviewBoundary(column + 1, frames: frames)) * scale
            drawPeak(canvas, peak, lane: overview, from: begin, to: end)
        }
    }

    private static func drawDetail(
        _ canvas: Canvas, _ tile: WaveformTile, _ zoom: WaveformTile.Zoom, viewport: Range<Double>
    ) {
        guard let rate = tile.sampleRate, let frames = tile.frameCount else { return }
        let scale = detail.width / (viewport.upperBound - viewport.lowerBound)
        canvas.context.saveGState()
        canvas.context.clip(to: detail)
        canvas.fill(detail, Palette.background)
        let start = max(viewport.lowerBound, 0)
        let end = min(viewport.upperBound, Double(frames) / Double(rate))
        let startX = (start - viewport.lowerBound) * scale
        let endX = (end - viewport.lowerBound) * scale
        canvas.fill(CGRect(x: detail.minX + startX, y: detail.minY, width: endX - startX, height: detail.height),
                    Palette.surface)
        for (column, peak) in zoom.extrema.enumerated() {
            guard let peak else { continue }
            let first = zoom.originFrame + column * zoom.strideFrames
            let lower = max(start, Double(first) / Double(rate))
            let upper = min(end, Double(first + zoom.strideFrames) / Double(rate))
            guard lower < upper else { continue }
            drawPeak(canvas, peak, lane: detail,
                     from: (lower - viewport.lowerBound) * scale, to: (upper - viewport.lowerBound) * scale)
        }
        canvas.fill(CGRect(x: detail.midX - 1, y: detail.minY, width: 2, height: detail.height), Palette.text)
        canvas.context.restoreGState()
    }

    private static func drawPeak(
        _ canvas: Canvas, _ peak: WaveformTile.Peak, lane: CGRect, from lower: CGFloat, to upper: CGFloat
    ) {
        let gain = (lane.height / 2 - 3) / 32768
        let top = lane.midY - CGFloat(peak.maximum) * gain
        let bottom = lane.midY - CGFloat(peak.minimum) * gain
        // A bin narrower than a pixel must not lose its extrema when it falls between pixel centers.
        let first = lower.rounded(.down)
        let last = upper.rounded(.up)
        canvas.fill(CGRect(x: lane.minX + first, y: top, width: last - first, height: max(1, bottom - top)), tint)
    }

    private static func drawProgress(_ canvas: Canvas, ratio: Double, progressOnly: Bool) {
        let position = overview.minX + ratio * overview.width
        if progressOnly {
            let fill = CGRect(x: overview.minX, y: overview.midY - 3, width: position - overview.minX, height: 6)
            canvas.fill(fill, tint)
        }
        let playhead = min(overview.maxX - 2, max(overview.minX, position - 1))
        canvas.fill(CGRect(x: playhead, y: overview.minY, width: 2, height: overview.height), Palette.text)
    }

    private static func drawMinuteTicks(_ canvas: Canvas, total: Double) {
        let step = max(1, ceil(total / 480)) * 60
        for time in stride(from: step, to: total, by: step) {
            let position = overview.minX + time / total * overview.width
            canvas.fill(CGRect(x: position.rounded(.down), y: overview.maxY + 2, width: 1, height: 4), Palette.dim)
        }
    }

    private static func drawCaption(_ canvas: Canvas, _ text: String, y baseline: CGFloat) {
        canvas.text(text, at: CGPoint(x: detail.minX, y: baseline),
                    TextStyle(size: 11, bold: true, color: Palette.dim))
    }

    private static func centerLabel(_ canvas: Canvas, _ text: String, y baseline: CGFloat) {
        canvas.text(text, at: CGPoint(x: detail.midX, y: baseline),
                    TextStyle(size: 16, bold: true, color: Palette.dim, align: .center))
    }
}
