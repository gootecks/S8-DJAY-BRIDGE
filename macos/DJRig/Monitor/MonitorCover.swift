import SwiftUI

/// A decorative sleeve for each side of the monitor, unrelated to the loaded track.
struct MonitorCover: View, Equatable {
    let left: Bool

    var body: some View {
        Canvas { context, size in
            var ink = context
            ink.scaleBy(x: size.width / 1000, y: size.height / 1000)
            if left {
                Self.coolSleeve(ink)
            } else {
                Self.warmSleeve(ink)
            }
            Self.grain(ink, light: left ? 0x9BC8FF : 0xFFDBB6)
        }
        .accessibilityHidden(true)
    }

    private static let field = Path(CGRect(x: 0, y: 0, width: 1000, height: 1000))

    private static func coolSleeve(_ ink: GraphicsContext) {
        ink.fill(field, with: wash([0x070932, 0x1B147B, 0x23175E], from: point(65, 130), to: point(950, 920)))
        ink.fill(field, with: halo(0x205EFA, strength: 0.70, at: point(190, 738), radius: 675))
        ink.fill(field, with: halo(0x6D28D8, strength: 0.55, at: point(855, 220), radius: 530))

        // Faint orbital traces leave some room around the brighter woven forms.
        ink.stroke(curve(point(-62, 536), [
            Cubic(21, 340, 263, 135, 578, 64), Cubic(767, 22, 937, 34, 1048, 114)
        ]), with: .color(tint(0xA697FF).opacity(0.28)), lineWidth: 3)
        ink.stroke(curve(point(-60, 502), [
            Cubic(76, 299, 277, 122, 545, 54), Cubic(749, 3, 931, 19, 1058, 94)
        ]), with: .color(tint(0x749DFF).opacity(0.16)), lineWidth: 2)
        ink.stroke(curve(point(112, 978), [
            Cubic(458, 1044, 797, 858, 1037, 559)
        ]), with: .color(tint(0xCB8DFF).opacity(0.25)), lineWidth: 3)

        let ribbon = violetRibbon()
        ribbon(ink)
        iceRibbon(ink)

        // At the left crossover the violet band comes forward; ice stays in front on the right.
        var overpass = ink
        var window = Path()
        window.move(to: point(180, 410))
        window.addLine(to: point(489, 410))
        window.addLine(to: point(477, 568))
        window.addLine(to: point(360, 585))
        window.addLine(to: point(180, 529))
        window.closeSubpath()
        overpass.clip(to: window)
        ribbon(overpass)
    }

    private static func violetRibbon() -> (GraphicsContext) -> Void {
        let violet = compound([
            curve(point(-47, 723), [
                Cubic(-10, 535, 173, 424, 381, 435), Cubic(541, 443, 684, 529, 712, 664),
                Cubic(742, 813, 584, 969, 400, 1013), Cubic(211, 1058, 24, 1006, -40, 932),
                Cubic(-95, 869, -82, 792, -47, 723)
            ], closed: true),
            curve(point(96, 737), [
                Cubic(133, 616, 261, 523, 417, 528), Cubic(527, 531, 596, 577, 606, 652),
                Cubic(621, 749, 513, 832, 395, 869), Cubic(266, 912, 139, 898, 94, 838),
                Cubic(69, 804, 81, 772, 96, 737)
            ], closed: true)
        ])
        let cutout = FillStyle(eoFill: true)
        let violetSheen = ramp([
            (0x2820A1, 0), (0x6838E5, 0.22), (0xDDADFF, 0.39), (0x8E50FE, 0.49),
            (0x3B2CAA, 0.67), (0x292AAD, 0.81), (0x737BFF, 0.92), (0x3432A2, 1)
        ], from: point(164, 1040), to: point(432, 402))
        let violetEdge = curve(point(-34, 696), [
            Cubic(41, 519, 246, 432, 385, 441), Cubic(539, 446, 670, 529, 702, 641)
        ])
        let violetGlint = curve(point(104, 870), [
            Cubic(184, 932, 347, 922, 489, 859), Cubic(569, 824, 623, 764, 639, 709)
        ])
        return { layer in
            layer.fill(violet, with: violetSheen, style: cutout)
            layer.stroke(violetEdge, with: .color(tint(0xE8BEFF).opacity(0.64)), lineWidth: 5)
            layer.stroke(violetGlint, with: .color(tint(0xFAD8FF).opacity(0.73)), lineWidth: 5)
        }
    }

    private static func iceRibbon(_ ink: GraphicsContext) {
        let ice = compound([
            curve(point(288, 510), [
                Cubic(315, 339, 453, 171, 641, 93), Cubic(811, 22, 974, 64, 1010, 189),
                Cubic(1041, 301, 942, 452, 788, 558), Cubic(627, 669, 424, 728, 326, 654),
                Cubic(289, 627, 274, 575, 288, 510)
            ], closed: true),
            curve(point(431, 485), [
                Cubic(467, 371, 570, 255, 705, 198), Cubic(802, 156, 892, 161, 913, 218),
                Cubic(941, 290, 871, 398, 750, 477), Cubic(619, 564, 489, 611, 445, 570),
                Cubic(423, 550, 421, 521, 431, 485)
            ], closed: true)
        ])
        let cutout = FillStyle(eoFill: true)
        let iceSheen = ramp([
            (0x3829AA, 0), (0x2824A9, 0.17), (0x4468F5, 0.32), (0x8EEBFF, 0.46),
            (0xF1FFFF, 0.56), (0x58C5FF, 0.69), (0x2465D5, 0.85), (0x221871, 1)
        ], from: point(240, 627), to: point(777, 138))
        ink.fill(ice, with: iceSheen, style: cutout)
        var polished = ink
        polished.clip(to: ice, style: cutout)
        polished.fill(field, with: halo(0xA16FFF, strength: 0.65, at: point(791, 543), radius: 295))
        polished.fill(field, with: halo(0xC1FAFF, strength: 0.80, at: point(493, 258), radius: 244))
        polished.stroke(curve(point(314, 450), [
            Cubic(376, 269, 526, 146, 671, 100), Cubic(801, 58, 895, 72, 956, 120)
        ]), with: wash([0x3869F4, 0xE6FCFF, 0x6C8EFA], from: point(326, 412), to: point(925, 96)), lineWidth: 8)
        polished.stroke(curve(point(416, 520), [
            Cubic(453, 351, 614, 221, 749, 178), Cubic(843, 147, 895, 156, 924, 189)
        ]), with: .color(tint(0xE4FFFF).opacity(0.74)), lineWidth: 6)
        polished.stroke(curve(point(503, 641), [
            Cubic(641, 634, 824, 534, 925, 419)
        ]), with: .color(tint(0xCFB6FF).opacity(0.55)), lineWidth: 4)
    }

    private static func warmSleeve(_ ink: GraphicsContext) {
        ink.fill(field, with: wash([0x6A183D, 0xBF3157, 0xF56A6D], from: point(5, 49), to: point(930, 555)))
        ink.fill(field, with: halo(0xFFA186, strength: 0.9, at: point(803, 84), radius: 568))
        ink.fill(field, with: halo(0xEC4B4C, strength: 0.5, at: point(38, 176), radius: 409))

        // A stack of curved silhouettes shifts from apricot light into oxblood.
        let highRidge = curve(point(-30, 440), [
            Cubic(144, 343, 218, 174, 439, 137), Cubic(674, 98, 768, 282, 1030, 300)
        ])
        let highFill = wash([0xEC5B65, 0xFFB38A, 0xFFE1A8], from: point(240, 105), to: point(809, 404))
        let highEdge = wash([0xF96470, 0xFFCFAA, 0xFF936A], from: point(5, 416), to: point(847, 237))
        ink.fill(land(highRidge), with: highFill)
        ink.stroke(highRidge, with: highEdge, lineWidth: 4)

        let roseRidge = curve(point(-30, 501), [
            Cubic(153, 441, 252, 243, 459, 215), Cubic(676, 186, 797, 360, 1030, 327)
        ])
        ink.fill(land(roseRidge), with: wash([0xB92A56, 0xEF5476, 0xFF8A75], from: point(38, 507), to: point(854, 287)))

        let paleRidge = curve(point(-30, 617), [
            Cubic(159, 550, 268, 320, 477, 280), Cubic(667, 244, 791, 454, 1030, 371)
        ])
        ink.fill(land(paleRidge), with: ramp([
            (0xEE6260, 0), (0xFFA17D, 0.29), (0xFFE5B5, 0.55), (0xFFB089, 0.78), (0xF77561, 1)
        ], from: point(86, 603), to: point(841, 303)))
        ink.stroke(paleRidge, with: .color(tint(0xFFCEAC).opacity(0.72)), lineWidth: 4)

        let coralRidge = curve(point(-30, 733), [
            Cubic(201, 657, 296, 495, 476, 424), Cubic(662, 350, 811, 524, 1030, 429)
        ])
        let coralFill = wash([0xFFA176, 0xF5544F, 0xB72E4D], from: point(823, 379), to: point(287, 885))
        ink.fill(land(coralRidge), with: coralFill)
        ink.stroke(curve(point(-24, 773), [
            Cubic(204, 687, 314, 540, 487, 470), Cubic(648, 404, 814, 555, 1023, 467)
        ]), with: wash([0xC73B52, 0xFFB185, 0xFFC999], from: point(84, 748), to: point(970, 460)), lineWidth: 5)

        let garnetRidge = curve(point(-30, 901), [
            Cubic(156, 840, 299, 615, 517, 587), Cubic(699, 563, 820, 636, 1030, 523)
        ])
        ink.fill(land(garnetRidge), with: ramp([
            (0xF15E53, 0), (0xC93851, 0.36), (0x9D254A, 0.68), (0x641834, 1)
        ], from: point(449, 574), to: point(677, 966)))
        let garnetEdge = wash([0xD54B5C, 0xFF9374, 0xFFB486], from: point(78, 863), to: point(1020, 531))
        ink.stroke(garnetRidge, with: garnetEdge, lineWidth: 4)

        let lowRidge = curve(point(-30, 1050), [
            Cubic(136, 960, 300, 813, 478, 756), Cubic(699, 685, 832, 758, 1030, 616)
        ])
        let lowFill = wash([0x9B294D, 0x671631, 0x401029], from: point(912, 620), to: point(270, 1060))
        ink.fill(land(lowRidge), with: lowFill)
        for step in 0 ..< 3 {
            let offset = CGFloat(step) * 30
            ink.stroke(curve(point(74, 1030 + offset), [
                Cubic(196, 964 + offset, 350, 844 + offset, 500, 801 + offset),
                Cubic(692, 746 + offset, 876, 781 + offset, 1044, 654 + offset)
            ]), with: .color(tint(0xFF8B83).opacity(0.25 - Double(step) * 0.05)), lineWidth: 3)
        }
    }

    private struct Cubic {
        let first: CGPoint
        let second: CGPoint
        let end: CGPoint

        init(
            _ firstX: CGFloat, _ firstY: CGFloat, _ secondX: CGFloat, _ secondY: CGFloat,
            _ endX: CGFloat, _ endY: CGFloat
        ) {
            first = CGPoint(x: firstX, y: firstY)
            second = CGPoint(x: secondX, y: secondY)
            end = CGPoint(x: endX, y: endY)
        }
    }

    private static func point(_ horizontal: CGFloat, _ vertical: CGFloat) -> CGPoint {
        CGPoint(x: horizontal, y: vertical)
    }

    private static func curve(_ start: CGPoint, _ cubics: [Cubic], closed: Bool = false) -> Path {
        Path { path in
            path.move(to: start)
            for cubic in cubics {
                path.addCurve(to: cubic.end, control1: cubic.first, control2: cubic.second)
            }
            if closed {
                path.closeSubpath()
            }
        }
    }

    private static func compound(_ contours: [Path]) -> Path {
        Path { path in
            for contour in contours {
                path.addPath(contour)
            }
        }
    }

    private static func land(_ ridge: Path) -> Path {
        var shape = ridge
        shape.addLine(to: point(1030, 1100))
        shape.addLine(to: point(-30, 1100))
        shape.closeSubpath()
        return shape
    }

    private static func tint(_ rgb: UInt32) -> Color {
        Color(
            red: Double((rgb >> 16) & 255) / 255,
            green: Double((rgb >> 8) & 255) / 255,
            blue: Double(rgb & 255) / 255
        )
    }

    private static func wash(_ colors: [UInt32], from start: CGPoint, to end: CGPoint) -> GraphicsContext.Shading {
        .linearGradient(Gradient(colors: colors.map(tint)), startPoint: start, endPoint: end)
    }

    private static func ramp(
        _ stops: [(UInt32, CGFloat)], from start: CGPoint, to end: CGPoint
    ) -> GraphicsContext.Shading {
        let gradient = Gradient(stops: stops.map { .init(color: tint($0.0), location: $0.1) })
        return .linearGradient(gradient, startPoint: start, endPoint: end)
    }

    private static func halo(
        _ rgb: UInt32, strength: Double, at center: CGPoint, radius: CGFloat
    ) -> GraphicsContext.Shading {
        let color = tint(rgb)
        return .radialGradient(
            Gradient(colors: [color.opacity(strength), color.opacity(0)]),
            center: center, startRadius: 0, endRadius: radius
        )
    }

    private static func grain(_ ink: GraphicsContext, light: UInt32) {
        var glints = Path()
        var flecks = Path()
        var state: UInt32 = 0x5E19_C2D5
        func sample() -> CGFloat {
            state = 1_664_525 &* state &+ 1_013_904_223
            return CGFloat(state >> 8) / 16_777_216
        }
        for index in 0 ..< 2400 {
            let horizontal = sample() * 1000
            let vertical = sample() * 1000
            let width = 0.9 + sample() * 2.8
            let rect = CGRect(x: horizontal, y: vertical, width: width, height: 1.9)
            if index.isMultiple(of: 3) {
                glints.addRect(rect)
            } else {
                flecks.addRect(rect)
            }
        }
        ink.fill(glints, with: .color(tint(light).opacity(0.29)))
        ink.fill(flecks, with: .color(.black.opacity(0.17)))
    }
}
