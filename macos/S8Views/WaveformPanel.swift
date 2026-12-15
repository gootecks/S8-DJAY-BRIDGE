import CoreGraphics

package enum WaveformPanel {
    private static let tint = RGB(47, 210, 198)
    private static let detail = CGRect(x: 12, y: 86, width: 456, height: 105)
    private static let overview = CGRect(x: 12, y: 212, width: 456, height: 37)

    package static func render(_ snapshot: WaveformSnapshot, tiles: [WaveformTile], zoomSeconds: Double) -> Bitmap {
        let verified = WaveformTile.orderedBundle(tiles.filter(snapshot.matches)) ?? []
        return render(snapshot, verified: verified, zoomSeconds: zoomSeconds)
    }

    package static func render(
        _ live: LiveWaveformReading, verified tiles: [WaveformTile], zoomSeconds: Double
    ) -> Bitmap {
        render(live, verified: tiles, zoomSeconds: zoomSeconds, playbackInferred: false)
    }

    static func render(
        _ live: LiveWaveformReading, verified tiles: [WaveformTile], zoomSeconds: Double,
        playbackInferred: Bool, cues: [DeckSnapshot.Cue] = []
    ) -> Bitmap {
        render(live.snapshot, verified: live.proofKey == nil ? [] : tiles,
               zoomSeconds: zoomSeconds, playbackInferred: playbackInferred, cues: cues)
    }

    private static func render(
        _ snapshot: WaveformSnapshot, verified tiles: [WaveformTile], zoomSeconds: Double,
        playbackInferred: Bool = false, cues: [DeckSnapshot.Cue] = []
    ) -> Bitmap {
        let canvas = Canvas()
        canvas.fill(CGRect(x: 0, y: 0, width: Metrics.width, height: Metrics.height), Palette.background)
        drawHeader(canvas, snapshot, playbackInferred: playbackInferred)
        drawLane(canvas, detail)
        drawLane(canvas, overview)

        let viewport = snapshot.viewport(seconds: zoomSeconds)
        let overviewTile = tiles.first

        let total = snapshot.total
        if let tile = overviewTile {
            drawOverview(canvas, tile)
            if let total, let viewport, drawDetail(canvas, tiles, viewport: viewport, total: total) {
                RigCueMarkers.draw(canvas, cues, total: total, in: detail, viewport: viewport)
                let cursor = CGRect(x: detail.midX - 1, y: detail.minY, width: 2, height: detail.height)
                canvas.fill(cursor, Palette.text)
                let seconds = viewport.upperBound - viewport.lowerBound
                let label = seconds.formatted(.number.precision(.fractionLength(0 ... 2)))
                drawCaption(canvas, "DETAIL  ·  \(label) s", y: 81)
            } else {
                centerLabel(canvas, "Zoom range not verified", y: detail.midY + 6)
            }
        } else {
            centerLabel(canvas, snapshot.fallback, y: detail.midY + 6)
        }

        var overviewLabel = overviewTile == nil ? "TRACK PROGRESS" : "TRACK OVERVIEW"
        if let total, let ratio = snapshot.progress {
            if drawProgress(canvas, ratio: ratio, progressOnly: overviewTile == nil, total: total, cues: cues) {
                overviewLabel += "  ·  SAVED CUES"
            }
            drawMinuteTicks(canvas, total: total)
        } else {
            centerLabel(canvas, "Progress unknown", y: overview.midY + 5)
        }
        drawCaption(canvas, overviewLabel, y: 206)
        return canvas.bitmap
    }

    private static func drawHeader(_ canvas: Canvas, _ snapshot: WaveformSnapshot, playbackInferred: Bool) {
        canvas.fill(CGRect(x: 12, y: 12, width: 56, height: 57), Palette.surface, radius: 5)
        canvas.text(snapshot.letter, at: CGPoint(x: 40, y: 57),
                    TextStyle(size: 46, bold: true, color: tint, align: .center))
        canvas.text(DeckTime.format(snapshot.elapsed), at: CGPoint(x: 82, y: 57),
                    TextStyle(size: 44, bold: true, color: Palette.text, maxWidth: 228))
        let status = snapshot.state.rawValue.uppercased() + (playbackInferred ? " (EST.)" : "")
        canvas.text(status, at: CGPoint(x: 468, y: 31),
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

    private struct Span {
        let zoom: WaveformTile.Zoom
        let bounds: Range<Double>

        init?(_ tile: WaveformTile, inTrack track: Range<Double>) {
            guard let zoom = tile.zoom, let end = zoom.endFrame() else { return nil }
            let start = max(track.lowerBound, Double(zoom.originFrame))
            let stop = min(track.upperBound, Double(end))
            guard start < stop else { return nil }
            self.zoom = zoom
            bounds = start ..< stop
        }
    }

    private struct DetailSlice {
        let zoom: WaveformTile.Zoom
        let frames: Range<Double>
    }

    /// Verify the entire visible in-track window before drawing. Use a coarser tile only
    /// where it supplies real samples not covered by a finer one; never bridge a hole.
    private static func detailSlices(_ spans: [Span], inTrack track: Range<Double>) -> [DetailSlice]? {
        var slices: [DetailSlice] = []
        var start = track.lowerBound
        while start < track.upperBound {
            var best: Span?
            for span in spans where span.bounds.contains(start) {
                if best.map({ span.zoom.strideFrames < $0.zoom.strideFrames }) != false {
                    best = span
                }
            }
            guard let span = best else { return nil }
            var end = span.bounds.upperBound
            for finer in spans where finer.zoom.strideFrames < span.zoom.strideFrames {
                let lowerBound = finer.bounds.lowerBound
                if lowerBound > start, lowerBound < end {
                    end = lowerBound
                }
            }
            slices.append(DetailSlice(zoom: span.zoom, frames: start ..< end))
            start = end
        }
        return slices
    }

    private static func drawDetail(
        _ canvas: Canvas, _ tiles: [WaveformTile], viewport: Range<Double>, total: Double
    ) -> Bool {
        guard let tile = tiles.first, let rate = tile.sampleRate, let frames = tile.frameCount else { return false }
        // Keep seam comparisons on the common PCM grid, not independently rounded seconds.
        let first = viewport.lowerBound * Double(rate)
        let last = viewport.upperBound * Double(rate)
        let start = max(0, first)
        let end = min(Double(frames), total * Double(rate), last)
        guard start < end else { return false }
        let track = start ..< end
        let spans = tiles.compactMap { Span($0, inTrack: track) }
        guard let slices = detailSlices(spans, inTrack: track) else { return false }

        let scale = detail.width / (last - first)
        canvas.context.saveGState()
        canvas.context.clip(to: detail)
        canvas.fill(detail, Palette.background)
        canvas.fill(CGRect(x: detail.minX + (start - first) * scale, y: detail.minY,
                           width: (end - start) * scale, height: detail.height), Palette.surface)
        for slice in slices {
            drawSlice(canvas, slice, viewportStart: first, scale: scale)
        }
        canvas.context.restoreGState()
        return true
    }

    private static func drawSlice(
        _ canvas: Canvas, _ slice: DetailSlice, viewportStart: Double, scale: Double
    ) {
        let zoom = slice.zoom
        let stride = Double(zoom.strideFrames)
        let origin = Double(zoom.originFrame)
        let count = Double(zoom.extrema.count)
        let firstBin = (slice.frames.lowerBound - origin) / stride
        let endBin = (slice.frames.upperBound - origin) / stride
        let firstColumn = Int(min(count, max(0, firstBin).rounded(.down)))
        let endColumn = Int(min(count, max(0, endBin).rounded(.up)))
        for column in firstColumn ..< endColumn {
            guard let peak = zoom.extrema[column] else { continue }
            let first = zoom.originFrame + column * zoom.strideFrames
            let lower = max(slice.frames.lowerBound, Double(first))
            let upper = min(slice.frames.upperBound, Double(first + zoom.strideFrames))
            guard lower < upper else { continue }
            drawPeak(canvas, peak, lane: detail,
                     from: (lower - viewportStart) * scale, to: (upper - viewportStart) * scale)
        }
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

    private static func drawProgress(
        _ canvas: Canvas, ratio: Double, progressOnly: Bool, total: Double, cues: [DeckSnapshot.Cue]
    ) -> Bool {
        let position = overview.minX + ratio * overview.width
        if progressOnly {
            let fill = CGRect(x: overview.minX, y: overview.midY - 3, width: position - overview.minX, height: 6)
            canvas.fill(fill, tint)
        }
        let hasCues = RigCueMarkers.draw(canvas, cues, total: total, in: overview)
        let playhead = min(overview.maxX - 2, max(overview.minX, position - 1))
        canvas.fill(CGRect(x: playhead, y: overview.minY, width: 2, height: overview.height), Palette.text)
        return hasCues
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
