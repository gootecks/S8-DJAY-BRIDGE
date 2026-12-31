import CoreGraphics
import Foundation

/// Scene drawing from public text and artwork, with locally generated visuals as a fallback.
enum AudienceArtScenes {
    static func nowPlaying(_ ctx: CGContext, _ bounds: CGRect, _ track: PublicTrack?) {
        let margin = bounds.height * 0.08
        guard let fields = AudienceArtCopy.fields(track) else {
            let side = min(bounds.width, bounds.height) * 0.45
            let square = CGRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
            drawArtwork(ctx, square, track?.artwork, fields: nil)
            return
        }
        let landscape = bounds.width >= bounds.height
        let side = landscape ? bounds.height * 0.5 : min(bounds.width * 0.6, bounds.height * 0.37)
        let art: CGRect
        let textBox: CGRect
        if landscape {
            art = CGRect(x: margin * 1.5, y: bounds.midY - side / 2, width: side, height: side)
            let left = art.maxX + margin
            textBox = CGRect(x: left, y: bounds.midY - side / 2, width: bounds.maxX - left - margin, height: side)
        } else {
            art = CGRect(x: bounds.midX - side / 2, y: bounds.height * 0.55, width: side, height: side)
            textBox = CGRect(
                x: margin,
                y: bounds.height * 0.1,
                width: bounds.width - margin * 2,
                height: bounds.height * 0.4
            )
        }
        drawArtwork(ctx, art, track?.artwork, fields: fields)
        drawTrack(ctx, fields, textBox, landscape ? .leading : .center, bounds.height / 1080)
    }

    private static func drawArtwork(
        _ ctx: CGContext, _ rect: CGRect, _ artwork: CGImage?, fields: (title: String, artist: String)?
    ) {
        guard let artwork else {
            fallbackArtwork(ctx, rect, fields.map { "\($0.title)\u{1f}\($0.artist)" })
            return
        }
        let width = CGFloat(artwork.width)
        let height = CGFloat(artwork.height)
        let scale = min(rect.width / width, rect.height / height)
        let fitted = CGRect(
            x: rect.midX - width * scale / 2,
            y: rect.midY - height * scale / 2,
            width: width * scale,
            height: height * scale
        )
        ctx.draw(artwork, in: fitted)
    }

    private static func drawTrack(
        _ ctx: CGContext, _ fields: (title: String, artist: String), _ textBox: CGRect,
        _ align: AudienceArtAlign, _ unit: CGFloat
    ) {
        let band = textBox.height / 4
        AudienceArtText.draw(
            AudienceArtCopy.nowPlayingLabel,
            in: ctx,
            rect: CGRect(x: textBox.minX, y: textBox.maxY - band * 0.7, width: textBox.width, height: band * 0.7),
            size: 40 * unit,
            color: AudienceArtColor.dimWhite,
            align: align
        )
        AudienceArtText.draw(
            fields.title,
            in: ctx,
            rect: CGRect(x: textBox.minX, y: textBox.midY - band * 0.2, width: textBox.width, height: band * 1.6),
            size: 110 * unit,
            color: AudienceArtColor.white,
            align: align
        )
        AudienceArtText.draw(
            fields.artist,
            in: ctx,
            rect: CGRect(x: textBox.minX, y: textBox.minY, width: textBox.width, height: band * 1.2),
            size: 70 * unit,
            fontName: "HelveticaNeue",
            color: AudienceArtColor.dimWhite,
            align: align
        )
    }

    /// Vary the generated artwork with shared text; otherwise use a fixed cool palette.
    private static func fallbackArtwork(_ ctx: CGContext, _ rect: CGRect, _ seed: String?) {
        let hash = seed.map(AudienceArtColor.hash) ?? 0
        let hue = seed == nil ? 0.58 : Double(hash % 360) / 360
        let shift = 0.08 + Double((hash >> 12) % 25) / 100
        ctx.saveGState()
        let corner = rect.width * 0.06
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil))
        ctx.clip()
        let colors = [AudienceArtColor.hsb(hue, 0.75, 0.85), AudienceArtColor.hsb(hue + shift, 0.85, 0.35)] as CFArray
        let space = CGColorSpace(name: CGColorSpace.sRGB)
        if let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1]) {
            ctx.drawLinearGradient(
                gradient,
                start: CGPoint(x: rect.minX, y: rect.maxY),
                end: CGPoint(x: rect.maxX, y: rect.minY),
                options: []
            )
        }
        let rings = 3 + Int((hash >> 24) % 4)
        let offset = 0.35 + Double((hash >> 32) % 30) / 100
        let centre = CGPoint(x: rect.minX + rect.width * offset, y: rect.midY)
        ctx.setLineWidth(rect.width * 0.012)
        for ring in 1 ... rings {
            ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.28 - Double(ring) * 0.03))
            let radius = rect.width * 0.14 * Double(ring)
            ctx.strokeEllipse(in: circle(centre, radius))
        }
        ctx.restoreGState()
    }

    static func countdown(_ ctx: CGContext, _ bounds: CGRect, _ seconds: Int) {
        let remaining = max(0, seconds)
        let unit = bounds.height / 1080
        let text = AudienceArtCopy.countdownText(remaining)
        if remaining <= 60 {
            let radius = min(bounds.width, bounds.height) * 0.42
            ctx.setLineCap(.round)
            ctx.setLineWidth(radius * 0.04)
            ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.15))
            ctx.strokeEllipse(in: circle(CGPoint(x: bounds.midX, y: bounds.midY), radius))
            if remaining > 0 {
                ctx.setStrokeColor(AudienceArtColor.hsb(0.55 - Double(60 - remaining) / 60 * 0.5, 0.8, 1))
                let start = CGFloat.pi / 2
                ctx.addArc(
                    center: CGPoint(x: bounds.midX, y: bounds.midY),
                    radius: radius,
                    startAngle: start,
                    endAngle: start - CGFloat.pi * 2 * CGFloat(remaining) / 60,
                    clockwise: true
                )
                ctx.strokePath()
            }
        }
        let box = CGRect(
            x: bounds.width * 0.1,
            y: bounds.midY - bounds.height * 0.25,
            width: bounds.width * 0.8,
            height: bounds.height * 0.5
        )
        AudienceArtText.draw(
            text,
            in: ctx,
            rect: box,
            size: 420 * unit,
            fontName: "Menlo-Bold",
            color: AudienceArtColor.white
        )
    }

    static func circle(_ centre: CGPoint, _ radius: CGFloat) -> CGRect {
        CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2)
    }
}
