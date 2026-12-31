import Foundation

/// Optional observations for a single loaded deck. Omission means unknown, not zero or false.
public struct DeckCoach: Equatable, Codable {
    private static let supportedSchema = "coach/1"

    package let schema: String
    package let bpm: Double?
    package let key: String?
    package let bar: Int?
    package let beat: Int?
    package let section: String?
    package let next: String?
    package let barIn: Int?
    package let barsToNext: Int?
    package let lineFader: Double?
    package let crossfader: Double?
    package let stemRoutingBlocked: Bool?
    package let drums: Double?
    package let bass: Double?
    package let harmonic: Double?
    package let vocals: Double?
    package let audible: Bool?

    package var isRoutedToMain: Bool {
        audible == true && (lineFader ?? 0) > 0
    }

    /// nil until Neural Mix reports levels. A malformed report isn't an omission.
    package private(set) var hasOpenStem: Bool?

    private enum CodingKeys: String, CodingKey {
        case schema, bpm, key, bar, beat, section, next, barIn, barsToNext
        case lineFader, crossfader, stemRoutingBlocked, drums, bass, harmonic, vocals, audible
    }

    package init(
        bpm: Double? = nil, key: String? = nil, bar: Int? = nil, beat: Int? = nil,
        section: String? = nil, next: String? = nil, barIn: Int? = nil, barsToNext: Int? = nil,
        lineFader: Double? = nil, drums: Double? = nil, bass: Double? = nil,
        harmonic: Double? = nil, vocals: Double? = nil, audible: Bool? = nil,
        crossfader: Double? = nil, stemRoutingBlocked: Bool? = nil
    ) {
        schema = Self.supportedSchema
        self.bpm = bpm.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        self.key = key.flatMap(Self.camelot)
        self.bar = bar.flatMap { $0 > 0 ? $0 : nil }
        self.beat = beat.flatMap { (1 ... 4).contains($0) ? $0 : nil }
        self.section = section.flatMap(Self.label)
        self.next = next.flatMap(Self.label)
        self.barIn = barIn.flatMap { $0 >= 0 ? $0 : nil }
        self.barsToNext = barsToNext.flatMap { $0 >= 0 ? $0 : nil }
        self.lineFader = Self.volume(lineFader, through: 1)
        self.crossfader = Self.volume(crossfader, through: 1)
        self.stemRoutingBlocked = stemRoutingBlocked
        self.drums = Self.volume(drums, through: 2)
        self.bass = Self.volume(bass, through: 2)
        self.harmonic = Self.volume(harmonic, through: 2)
        self.vocals = Self.volume(vocals, through: 2)
        self.audible = audible
        if drums != nil || bass != nil || harmonic != nil || vocals != nil {
            hasOpenStem = (self.drums ?? 0) > 0 || (self.bass ?? 0) > 0
                || (self.harmonic ?? 0) > 0 || (self.vocals ?? 0) > 0
        }
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        guard try values.decode(String.self, forKey: .schema) == Self.supportedSchema else {
            throw DecodingError.dataCorruptedError(
                forKey: .schema, in: values, debugDescription: "Unsupported deck Coach schema"
            )
        }
        self.init(
            bpm: try? values.decode(Double.self, forKey: .bpm),
            key: try? values.decode(String.self, forKey: .key),
            bar: try? values.decode(Int.self, forKey: .bar),
            beat: try? values.decode(Int.self, forKey: .beat),
            section: try? values.decode(String.self, forKey: .section),
            next: try? values.decode(String.self, forKey: .next),
            barIn: try? values.decode(Int.self, forKey: .barIn),
            barsToNext: try? values.decode(Int.self, forKey: .barsToNext),
            lineFader: try? values.decode(Double.self, forKey: .lineFader),
            drums: try? values.decode(Double.self, forKey: .drums),
            bass: try? values.decode(Double.self, forKey: .bass),
            harmonic: try? values.decode(Double.self, forKey: .harmonic),
            vocals: try? values.decode(Double.self, forKey: .vocals),
            audible: try? values.decode(Bool.self, forKey: .audible),
            crossfader: try? values.decode(Double.self, forKey: .crossfader),
            stemRoutingBlocked: try? values.decode(Bool.self, forKey: .stemRoutingBlocked)
        )
        func supplied(_ key: CodingKeys) -> Bool {
            values.contains(key) && (try? values.decodeNil(forKey: key)) != true
        }
        if hasOpenStem == nil, supplied(.drums) || supplied(.bass) || supplied(.harmonic) || supplied(.vocals) {
            hasOpenStem = false
        }
    }

    private static func camelot(_ key: String) -> String? {
        let number = key.dropLast()
        guard key.last == "A" || key.last == "B", number.first != "0",
              number.utf8.allSatisfy({ (48 ... 57).contains($0) }),
              let step = Int(number), (1 ... 12).contains(step)
        else { return nil }
        return key
    }

    private static func label(_ text: String) -> String? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty || value.rangeOfCharacter(from: .controlCharacters) != nil ? nil : value
    }

    private static func volume(_ value: Double?, through maximum: Double) -> Double? {
        value.flatMap { (0 ... maximum).contains($0) ? $0 : nil }
    }
}
