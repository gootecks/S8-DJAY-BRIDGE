import CoreGraphics
import Foundation

/// Animated scenes. Motion depends only on `phase`, so a given phase always draws the same picture.
extension AudienceArtScenes {
    static func celebration(_ ctx: CGContext, _ bounds: CGRect, _ phase: Double) {
        let unit = bounds.height / 1080
        let span = min(bounds.width, bounds.height)
        ctx.setLineCap(.round)
        ctx.setLineWidth(max(2, span * 0.006))
        for burst in 0 ..< 10 {
            let period = 3.6
            let local = (phase - Double(burst) * 0.4).truncatingRemainder(dividingBy: period)
            guard phase >= Double(burst) * 0.4, local >= 0 else { continue }
            let cycle = Int((phase - Double(burst) * 0.4) / period)
            let hash = AudienceArtColor.hash("burst\(burst).\(cycle)")
            let progress = local / period
            let centre = CGPoint(
                x: bounds.minX + bounds.width * (0.1 + Double(hash % 80) / 100),
                y: bounds.minY + bounds.height * (0.3 + Double((hash >> 8) % 60) / 100)
            )
            let radius = span * 0.28 * (1 - pow(1 - progress, 2))
            let hue = Double((hash >> 16) % 100) / 100
            ctx.setStrokeColor(AudienceArtColor.hsb(hue, 0.7, 1, max(0, 1 - progress)))
            for ray in 0 ..< 18 {
                let angle = Double(ray) / 18 * .pi * 2
                let inner = radius * 0.75
                ctx.move(to: CGPoint(x: centre.x + cos(angle) * inner, y: centre.y + sin(angle) * inner))
                ctx.addLine(to: CGPoint(x: centre.x + cos(angle) * radius, y: centre.y + sin(angle) * radius))
            }
            ctx.strokePath()
        }
        AudienceArtText.draw(
            AudienceArtCopy.celebrationYear,
            in: ctx,
            rect: CGRect(
                x: bounds.width * 0.05,
                y: bounds.midY - bounds.height * 0.05,
                width: bounds.width * 0.9,
                height: bounds.height * 0.4
            ),
            size: 380 * unit,
            color: AudienceArtColor.white
        )
        AudienceArtText.draw(
            AudienceArtCopy.celebrationGreeting,
            in: ctx,
            rect: CGRect(
                x: bounds.width * 0.05,
                y: bounds.height * 0.18,
                width: bounds.width * 0.9,
                height: bounds.height * 0.15
            ),
            size: 110 * unit,
            color: AudienceArtColor.dimWhite
        )
    }

    /// A fresh external frame, aspect-fit on black, or generated motion when there is none.
    static func visual(_ ctx: CGContext, _ bounds: CGRect, _ phase: Double, _ frame: CGImage?) {
        if let frame {
            let scale = min(bounds.width / CGFloat(frame.width), bounds.height / CGFloat(frame.height))
            let size = CGSize(width: CGFloat(frame.width) * scale, height: CGFloat(frame.height) * scale)
            let target = CGRect(
                x: bounds.midX - size.width / 2,
                y: bounds.midY - size.height / 2,
                width: size.width,
                height: size.height
            )
            ctx.draw(frame, in: target)
            return
        }
        let centre = CGPoint(x: bounds.midX, y: bounds.midY)
        let span = min(bounds.width, bounds.height)
        ctx.setLineCap(.round)
        for ring in 0 ..< 7 {
            let index = Double(ring)
            let radius = span * (0.12 + index * 0.06)
            let start = phase * (0.3 + index * 0.07) * (ring % 2 == 0 ? 1 : -1)
            ctx.setLineWidth(span * 0.018)
            ctx.setStrokeColor(AudienceArtColor.hsb(phase * 0.03 + index * 0.09, 0.75, 0.95, 0.9))
            ctx.addArc(
                center: centre,
                radius: radius,
                startAngle: start,
                endAngle: start + .pi * (0.8 + index * 0.1),
                clockwise: false
            )
            ctx.strokePath()
        }
    }
}
