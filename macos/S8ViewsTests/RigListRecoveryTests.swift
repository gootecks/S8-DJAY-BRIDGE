import CoreGraphics
@testable import S8Views
import XCTest

final class RigListRecoveryTests: XCTestCase {
    private let loadAndEject = "Off-air, load and eject a test track on each empty deck."
    private let coldReason = "Deck A: A/B/C/D unknown since restart."
    private let partner = DeckSnapshot(deck: 3, title: "Partner track", duration: 180)
    private let rows = (1 ... 9).map { RigListRow(id: "\($0)", title: "Track \($0)", subtitle: "Artist") }

    func testAllPeerNamesAndInstructionsFitEvenTheSmallestCustomMain() throws {
        let layouts = RigPageLayout.presets.map(\.layout) + [smallLayout(), smallLayout(height: 140)]
        let cases = [
            ("Deck A: B/C/D unknown since restart.", loadAndEject),
            (coldReason, loadAndEject),
            ("Deck A blocked by Deck D: Live data missing.", "Restore the djay feed off-air."),
            // The longest reason and longest instruction together stress the smallest main frame.
            ("Deck A blocked by Deck D: Track position unknown.", loadAndEject)
        ]
        let canvas = Canvas()
        for layout in layouts {
            for (reason, instruction) in cases {
                let recovery = RigListRecoveryLayout(
                    canvas, instruction: instruction, reason: reason, hasRows: true, in: layout.main
                )
                let context = "\(layout.main): \(reason)"
                XCTAssertEqual(recovery.reasonLines.joined(separator: " "), reason, context)
                XCTAssertEqual(recovery.instructionLines.joined(separator: " "), instruction, context)
                try assertUntruncated(recovery.reasonLines, recovery.reasonStyle, canvas: canvas, context: context)
                try assertUntruncated(
                    recovery.instructionLines, recovery.instructionStyle, canvas: canvas, context: context
                )
                XCTAssertGreaterThanOrEqual(recovery.rows.height, recovery.rowStep, context)
                XCTAssertGreaterThan(recovery.block.minY, recovery.rows.maxY, context)
                XCTAssertTrue(layout.main.contains(recovery.block), context)
                if RigPageLayout.presets.contains(where: { $0.layout == layout }) {
                    XCTAssertEqual(recovery.instructionStyle.size, 24, context)
                }
            }
        }
    }

    func testCompactBrowseRendersRecoveryAndRetainsTargetSelectionAndFooter() {
        let layout = smallLayout()
        let baseline = render(layout: layout, deck: 1, selection: 8, recovery: nil)
        let blocked = render(layout: layout, deck: 1, selection: 8, recovery: loadAndEject)
        let otherSelection = render(layout: layout, deck: 1, selection: 7, recovery: loadAndEject)
        let otherTarget = render(layout: layout, deck: 2, selection: 8, recovery: loadAndEject)
        let recovery = RigListRecoveryLayout(
            Canvas(), instruction: loadAndEject, reason: coldReason, hasRows: true, in: layout.main
        )
        assertRecoveryBackground(blocked, in: recovery.block)
        XCTAssertTrue(pixelsDiffer(blocked, otherSelection, in: recovery.rows), "Selected track must stay visible")
        let header = CGRect(
            x: layout.main.minX, y: layout.main.minY, width: layout.main.width,
            height: recovery.rows.minY - layout.main.minY
        )
        XCTAssertTrue(pixelsDiffer(blocked, otherTarget, in: header), "Target deck must stay visible")
        XCTAssertFalse(pixelsDiffer(blocked, baseline, in: layout.footer), "Recovery must not overwrite the footer")
    }

    func testRecoveryRendersEvenWithoutRows() {
        let layout = smallLayout()
        let list = RigList(source: "Library", rows: [], selection: nil, message: coldReason, recovery: loadAndEject)
        let image = RigPageRenderer.render(RigPageInput(
            page: .browser, deck: DeckSnapshot(deck: 1), list: list, layout: layout
        ))
        let recovery = RigListRecoveryLayout(
            Canvas(), instruction: loadAndEject, reason: coldReason, hasRows: false, in: layout.main
        )
        assertRecoveryBackground(image, in: recovery.block)
    }

    private func assertRecoveryBackground(_ image: Bitmap, in block: CGRect) {
        let amber = Pixel(red: Palette.amber.red, green: Palette.amber.green, blue: Palette.amber.blue)
        XCTAssertEqual(image.pixel(column: Int(block.minX) + 1, row: Int(block.midY)), amber)
    }

    private func assertUntruncated(_ lines: [String], _ style: TextStyle, canvas: Canvas, context: String) throws {
        let width = try XCTUnwrap(style.maxWidth)
        for line in lines {
            XCTAssertLessThanOrEqual(canvas.measure(line, style), width, context)
        }
    }

    private func smallLayout(height: CGFloat = 96) -> RigPageLayout {
        RigPageLayout.standard.setting(.main, to: CGRect(x: 4, y: 36, width: 200, height: height))
    }

    private func render(layout: RigPageLayout, deck: Int, selection: Int, recovery: String?) -> Bitmap {
        let list = RigList(source: "Library", rows: rows, selection: selection, message: coldReason, recovery: recovery)
        return RigPageRenderer.render(RigPageInput(
            page: .browser, deck: DeckSnapshot(deck: deck), partner: partner, list: list, layout: layout
        ))
    }

    private func pixelsDiffer(_ lhs: Bitmap, _ rhs: Bitmap, in rect: CGRect) -> Bool {
        (Int(rect.minY) ..< Int(rect.maxY)).contains { row in
            (Int(rect.minX) ..< Int(rect.maxX)).contains { column in
                lhs.pixel(column: column, row: row) != rhs.pixel(column: column, row: row)
            }
        }
    }
}
