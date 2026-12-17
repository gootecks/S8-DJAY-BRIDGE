import Foundation
import S8Views

/// Offline input for rendering the same page and RGB565 colors as the physical screen.
struct RigPageFixture: Decodable {
    private struct Row: Decodable {
        let id: String
        let title: String
        let subtitle: String
    }

    private struct List: Decodable {
        let source: String
        let rows: [Row]
        let selection: Int?
        let message: String?
    }

    private struct PhraseLock: Decodable {
        let locked: Bool
        let offsetBeats: Double
    }

    private let page: RigPage
    private let deck: DeckSnapshot
    private let partner: DeckSnapshot?
    private let physicalPartner: DeckSnapshot?
    private let phraseLock: PhraseLock?
    private let list: List?

    static func write(input: String, output: String) throws {
        let source = try Data(contentsOf: URL(fileURLWithPath: input))
        let fixture = try JSONDecoder().decode(Self.self, from: source)
        let list = fixture.list.map { list in
            let rows = list.rows.map { RigListRow(id: $0.id, title: $0.title, subtitle: $0.subtitle) }
            return RigList(source: list.source, rows: rows, selection: list.selection, message: list.message)
        }
        var page = RigPageInput(page: fixture.page, deck: fixture.deck, partner: fixture.partner, list: list)
        page.physicalPartner = fixture.physicalPartner
        page.phraseLock = fixture.phraseLock.map { $0.locked ? .locked : .offset($0.offsetBeats) }
        try write(page, output: output)
    }

    static func writePractice(input: String, prefix: String) throws {
        let document = try PracticeDocument.load(URL(fileURLWithPath: input))
        let deck = document.frames.first?.deck ?? DeckSnapshot(deck: 1, notice: "No live deck data")
        for (index, card) in document.cards.enumerated() {
            var page = RigPageInput(page: .deck, deck: deck)
            page.practice = card
            try write(page, output: "\(prefix)-\(index + 1)-\(card.kind.rawValue).png")
        }
        if let frame = document.frames.first {
            for speed in [1, 4] {
                try write(frame.preview(left: true, speed: speed), output: "\(prefix)-replay-\(speed)x.png")
            }
        }
    }

    private static func write(_ page: RigPageInput, output: String) throws {
        guard let literal = S8Frame.make(screen: .left, bitmap: RigPageRenderer.render(page)),
              let bitmap = S8Frame.decodeLiteral(literal), bitmap.writePNG(to: URL(fileURLWithPath: output))
        else { throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: output]) }
    }
}
