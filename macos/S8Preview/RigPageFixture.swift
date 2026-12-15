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

    private let page: RigPage
    private let deck: DeckSnapshot
    private let partner: DeckSnapshot?
    private let physicalPartner: DeckSnapshot?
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
        guard let literal = S8Frame.make(screen: .left, bitmap: RigPageRenderer.render(page)),
              let bitmap = S8Frame.decodeLiteral(literal), bitmap.writePNG(to: URL(fileURLWithPath: output))
        else { throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: output]) }
    }
}
