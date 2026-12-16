import CoreGraphics
import Foundation

public enum RigFooterModule: String, CaseIterable, Codable {
    case partner, status, hidden
}

public enum RigDeckMode: String, CaseIterable, Codable {
    case standard, waveform
}

/// Where a rig page puts its main content and its compact footer on a 480x272 panel.
/// Coordinates are top-left origin and always sit below the page strip.
public struct RigPageLayout: Equatable, Codable {
    public enum Region: String, CaseIterable {
        case main
        case footer

        public var title: String {
            self == .main ? "Main" : "Footer"
        }
    }

    public static let stripHeight: CGFloat = 34
    /// Everything must stay inside this rectangle: 4 px from the sides and bottom, below the strip.
    public static let safeArea = CGRect(x: 4, y: stripHeight, width: 472, height: 234)
    public static let minimumMain = CGSize(width: 200, height: 96)
    public static let minimumFooter = CGSize(width: 160, height: 28)

    public static let standard = RigPageLayout(
        accent: "00A8FF",
        main: CGRect(x: 4, y: 36, width: 472, height: 182),
        footer: CGRect(x: 4, y: 222, width: 472, height: 46)
    )

    public var accent: String
    /// A show-only token. Standalone layouts use the internal panel background.
    package var showBackground: String?
    public var main: CGRect
    public var footer: CGRect
    public var footerModule: RigFooterModule
    public var deckMode: RigDeckMode

    public init(
        accent: String, main: CGRect, footer: CGRect,
        footerModule: RigFooterModule = .partner, deckMode: RigDeckMode = .standard
    ) {
        self.accent = accent
        self.main = main
        self.footer = footer
        self.footerModule = footerModule
        self.deckMode = deckMode
    }

    public func frame(_ region: Region) -> CGRect {
        region == .main ? main : footer
    }

    public static func minimum(_ region: Region) -> CGSize {
        region == .main ? minimumMain : minimumFooter
    }

    public func setting(_ region: Region, to frame: CGRect) -> RigPageLayout {
        var copy = self
        if region == .main {
            copy.main = frame
        } else {
            copy.footer = frame
        }
        return copy
    }

    // MARK: Validation

    /// Plain-language reasons the layout cannot be drawn readably; empty when valid.
    public var problems: [String] {
        var found: [String] = []
        if !Self.isHexColour(accent) {
            found.append("Accent must be six hex digits such as 00A8FF.")
        } else if Self.contrastOnBlack(accent) < 3 {
            found.append("Accent is too dark to read on the panel background.")
        }
        for region in Region.allCases {
            found.append(contentsOf: Self.problems(of: frame(region), region: region))
        }
        if regionsOverlap {
            found.append("Main and footer overlap.")
        }
        return found
    }

    public var isValid: Bool {
        problems.isEmpty
    }

    private var regionsOverlap: Bool {
        guard footerModule != .hidden else { return false }
        let overlap = main.intersection(footer)
        return !overlap.isNull && !overlap.isEmpty
    }

    private static func problems(of frame: CGRect, region: Region) -> [String] {
        let name = region.title
        let values = [frame.origin.x, frame.origin.y, frame.size.width, frame.size.height]
        guard values.allSatisfy({ $0.isFinite && $0 == $0.rounded() }) else {
            return ["\(name) must use whole-pixel numbers."]
        }
        var found: [String] = []
        if !safeArea.contains(frame) {
            found.append("\(name) must stay inside the safe area (x 4–476, y 34–268).")
        }
        let least = minimum(region)
        if frame.size.width < least.width || frame.size.height < least.height {
            found.append("\(name) must be at least \(Int(least.width))×\(Int(least.height)) to stay readable.")
        }
        return found
    }

    public static func isHexColour(_ text: String) -> Bool {
        text.utf8.count == 6 && text.unicodeScalars.allSatisfy(\.properties.isASCIIHexDigit)
    }

    /// WCAG contrast ratio of a six-digit colour against black.
    package static func contrastOnBlack(_ hex: String) -> Double {
        guard isHexColour(hex), let value = UInt32(hex, radix: 16) else { return 0 }
        func channel(_ shift: UInt32) -> Double {
            let unit = Double((value >> shift) & 0xFF) / 255
            return unit <= 0.03928 ? unit / 12.92 : pow((unit + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
        return (luminance + 0.05) / 0.05
    }

    // MARK: Editing helpers

    /// Rounds to whole pixels, enforces the minimum size and pulls the frame inside the safe area.
    public static func clamped(_ frame: CGRect, region: Region) -> CGRect {
        let least = minimum(region)
        let width = min(max(frame.width.rounded(), least.width), safeArea.width)
        let height = min(max(frame.height.rounded(), least.height), safeArea.height)
        let originX = min(max(frame.minX.rounded(), safeArea.minX), safeArea.maxX - width)
        let originY = min(max(frame.minY.rounded(), safeArea.minY), safeArea.maxY - height)
        return CGRect(x: originX, y: originY, width: width, height: height)
    }

    /// Replaces one region with a clamped frame, unless the two visible regions would overlap.
    public func replacing(_ region: Region, with frame: CGRect) -> RigPageLayout? {
        let candidate = setting(region, to: Self.clamped(frame, region: region))
        return candidate.regionsOverlap ? nil : candidate
    }

    public func withAccent(_ hex: String) -> RigPageLayout {
        var copy = self
        copy.accent = hex.uppercased()
        return copy
    }

    // MARK: Presets and themes

    public struct Preset: Equatable {
        public let id: String
        public let title: String
        public let layout: RigPageLayout
    }

    public struct Theme: Equatable {
        public let title: String
        public let accent: String
    }

    public static let presets: [Preset] = [
        Preset(id: "standard", title: "Standard", layout: .standard),
        Preset(id: "focus", title: "Focus: slim footer", layout: RigPageLayout(
            accent: standard.accent,
            main: CGRect(x: 4, y: 36, width: 472, height: 200),
            footer: CGRect(x: 4, y: 240, width: 472, height: 28)
        )),
        Preset(id: "partner", title: "Partner: tall footer", layout: RigPageLayout(
            accent: standard.accent,
            main: CGRect(x: 4, y: 36, width: 472, height: 150),
            footer: CGRect(x: 4, y: 190, width: 472, height: 78)
        )),
        Preset(id: "side", title: "Side footer", layout: RigPageLayout(
            accent: standard.accent,
            main: CGRect(x: 4, y: 36, width: 308, height: 232),
            footer: CGRect(x: 316, y: 36, width: 160, height: 232)
        ))
    ]

    public static let themes: [Theme] = [
        Theme(title: "Blue", accent: "00A8FF"),
        Theme(title: "Amber", accent: "FFB832"),
        Theme(title: "Green", accent: "3DDC84"),
        Theme(title: "Magenta", accent: "FF4FB0"),
        Theme(title: "Teal", accent: "20D0C0")
    ]

    // MARK: Codable (readable, strict JSON)
}

private struct Box: Codable, Equatable {
    let originX: Double
    let originY: Double
    let width: Double
    let height: Double

    private enum CodingKeys: String, CodingKey {
        case originX = "x", originY = "y", width, height
    }

    init(_ rect: CGRect) {
        originX = rect.origin.x
        originY = rect.origin.y
        width = rect.size.width
        height = rect.size.height
    }

    var rect: CGRect {
        CGRect(x: originX, y: originY, width: width, height: height)
    }
}

public extension RigPageLayout {
    private enum CodingKeys: String, CodingKey { case accent, main, footer, footerModule, deckMode }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        accent = try container.decode(String.self, forKey: .accent)
        main = try container.decode(Box.self, forKey: .main).rect
        footer = try container.decode(Box.self, forKey: .footer).rect
        footerModule = try container.decodeWhenPresent(RigFooterModule.self, forKey: .footerModule) ?? .partner
        deckMode = try container.decodeWhenPresent(RigDeckMode.self, forKey: .deckMode) ?? .standard
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(accent, forKey: .accent)
        try container.encode(Box(main), forKey: .main)
        try container.encode(Box(footer), forKey: .footer)
        if footerModule != .partner {
            try container.encode(footerModule, forKey: .footerModule)
        }
        if deckMode != .standard {
            try container.encode(deckMode, forKey: .deckMode)
        }
    }
}
