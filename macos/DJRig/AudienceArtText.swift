import CoreGraphics
import CoreText
import Foundation

enum AudienceArtAlign {
    case leading
    case center
}

/// CoreText drawing into a bitmap context. Text shrinks to fit, then truncates; never overflows `rect`.
enum AudienceArtText {
    private static func line(_ text: String, fontName: String, size: CGFloat, color: CGColor) -> CTLine {
        let font = CTFontCreateWithName(fontName as CFString, size, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    }

    static func draw(
        _ text: String,
        in ctx: CGContext,
        rect: CGRect,
        size: CGFloat,
        fontName: String = "HelveticaNeue-Bold",
        color: CGColor,
        align: AudienceArtAlign = .center
    ) {
        guard !text.isEmpty, rect.width > 1, size > 1 else { return }
        var ctLine = line(text, fontName: fontName, size: size, color: color)
        let natural = CGFloat(CTLineGetTypographicBounds(ctLine, nil, nil, nil))
        if natural > rect.width {
            let fitted = max(size * 0.5, size * rect.width / natural)
            ctLine = line(text, fontName: fontName, size: fitted, color: color)
            if CGFloat(CTLineGetTypographicBounds(ctLine, nil, nil, nil)) > rect.width {
                let ellipsis = line("\u{2026}", fontName: fontName, size: fitted, color: color)
                ctLine = CTLineCreateTruncatedLine(ctLine, Double(rect.width), .end, ellipsis) ?? ctLine
            }
        }
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(ctLine, &ascent, &descent, nil))
        let originX = align == .center ? rect.midX - width / 2 : rect.minX
        let baseline = rect.midY - (ascent - descent) / 2
        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(x: originX, y: baseline)
        CTLineDraw(ctLine, ctx)
        ctx.restoreGState()
    }
}

/// Deterministic colours; no randomness, so identical input always yields identical pictures.
enum AudienceArtColor {
    static func hash(_ text: String) -> UInt64 {
        var value: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in text.utf8 {
            value = (value ^ UInt64(byte)) &* 0x100_0000_01B3
        }
        return value
    }

    static func hsb(_ hue: Double, _ sat: Double, _ bri: Double, _ alpha: Double = 1) -> CGColor {
        let wrapped = hue - hue.rounded(.down)
        let sector = wrapped * 6
        let index = Int(sector) % 6
        let frac = sector - Double(Int(sector))
        let low = bri * (1 - sat)
        let fall = bri * (1 - sat * frac)
        let rise = bri * (1 - sat * (1 - frac))
        switch index {
        case 0: return CGColor(red: bri, green: rise, blue: low, alpha: alpha)
        case 1: return CGColor(red: fall, green: bri, blue: low, alpha: alpha)
        case 2: return CGColor(red: low, green: bri, blue: rise, alpha: alpha)
        case 3: return CGColor(red: low, green: fall, blue: bri, alpha: alpha)
        case 4: return CGColor(red: rise, green: low, blue: bri, alpha: alpha)
        default: return CGColor(red: bri, green: low, blue: fall, alpha: alpha)
        }
    }

    static let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
    static let dimWhite = CGColor(red: 1, green: 1, blue: 1, alpha: 0.65)
}
