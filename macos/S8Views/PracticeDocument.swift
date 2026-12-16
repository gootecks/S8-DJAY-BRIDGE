import Foundation

/// A local, data-only export. Neither a page assignment nor part of a shared show.
package struct PracticeDocument: Decodable {
    package enum Failure: LocalizedError {
        case version, content

        package var errorDescription: String? {
            switch self {
            case .version: "Missing or unsupported practice version. Expected practice/1."
            case .content: "Invalid practice/1 cards or replay snapshots. Check the fields and frame times."
            }
        }
    }

    package struct Frame: Decodable {
        package let offset: TimeInterval
        package let transition: String?
        package let deck: DeckSnapshot
        package let partner: DeckSnapshot

        package func preview(left: Bool, speed: Int) -> RigPageInput {
            var layout = RigPageLayout.standard
            layout.footerModule = .status
            var input = RigPageInput(page: .deck, deck: left ? deck : partner, layout: layout)
            input.replaySpeed = speed
            return input
        }

        fileprivate var valid: Bool {
            guard (1 ... 4).contains(deck.deck), !deck.deck.isMultiple(of: 2),
                  partner.deck == 2 || partner.deck == 4,
                  transition.map(PracticeDocument.validLabel) ?? true else { return false }
            return Self.validSnapshot(deck) && Self.validSnapshot(partner)
        }

        private static func validSnapshot(_ snapshot: DeckSnapshot) -> Bool {
            guard snapshot.schema == DeckSnapshot.supportedSchema, snapshot.analysis == nil else { return false }
            return [snapshot.duration, snapshot.elapsed, snapshot.remaining].allSatisfy { time in
                time.map { (0 ... 86400).contains($0) } ?? true
            }
        }
    }

    package let cards: [PracticeCard]
    package let frames: [Frame]

    private enum CodingKeys: CodingKey { case schema, cards, frames }

    package init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        guard (try? values.decode(String.self, forKey: .schema)) == "practice/1" else { throw Failure.version }
        cards = try values.decode([PracticeCard].self, forKey: .cards)
        frames = try values.decodeIfPresent([Frame].self, forKey: .frames) ?? []
        guard !cards.isEmpty || !frames.isEmpty, cards.count <= 64,
              frames.isEmpty || (frames.count >= 2 && frames.first?.offset == 0) else { throw Failure.content }
        var previous = -1.0
        for frame in frames {
            guard frame.valid, frame.offset > previous, frame.offset <= 86400 else { throw Failure.content }
            previous = frame.offset
        }
    }

    package static func load(_ url: URL) throws -> Self {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        guard let data = try file.read(upToCount: byteLimit + 1) else { throw Failure.content }
        return try decode(data)
    }

    private static let byteLimit = 2 * 1024 * 1024

    package static func decode(_ data: Data) throws -> Self {
        guard data.count <= byteLimit else { throw Failure.content }
        do {
            return try JSONDecoder().decode(Self.self, from: data)
        } catch is DecodingError {
            throw Failure.content
        }
    }

    fileprivate static func validLabel(_ value: String) -> Bool {
        value.count <= 100 && !value.allSatisfy(\.isWhitespace)
            && value.rangeOfCharacter(from: .controlCharacters) == nil
    }
}

extension PracticeDocument.Frame {
    private enum CodingKeys: String, CodingKey {
        case offset = "at"
        case transition, deck, partner
    }
}

/// Only measured or planned fields supplied by the producer. No local score or recommendation.
package struct PracticeCard: Decodable, Equatable {
    package enum Kind: String, Decodable {
        case drill, challenge, postMix, setPlan
    }

    package let kind: Kind
    package let title: String
    package let lines: [String]

    private enum CodingKeys: String, CodingKey {
        case kind, from, section, move, measurement, next, position, total, deviation
        case destination = "to"
    }

    package init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func label(_ key: CodingKeys) throws -> String {
            let value = try values.decode(String.self, forKey: key)
            guard PracticeDocument.validLabel(value) else { throw PracticeDocument.Failure.content }
            return value
        }
        kind = try values.decode(Kind.self, forKey: .kind)
        switch kind {
        case .drill, .challenge:
            title = kind == .drill ? "Tagged drill" : "Challenge"
            lines = try [
                label(.from), "→ " + label(.destination), "Target: " + label(.section), "Move: " + label(.move)
            ]
        case .postMix:
            title = "Post-mix"
            lines = try [label(.from), "→ " + label(.destination), "Measured: " + label(.measurement)]
        case .setPlan:
            let position = try values.decode(Int.self, forKey: .position)
            let total = try values.decode(Int.self, forKey: .total)
            guard position > 0, position <= total else { throw PracticeDocument.Failure.content }
            title = "Set plan"
            lines = try ["Next: " + label(.next), "Place: \(position) of \(total)", "Deviation: " + label(.deviation)]
        }
    }
}
