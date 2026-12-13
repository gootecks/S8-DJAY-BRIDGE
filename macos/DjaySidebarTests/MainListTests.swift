import CoreGraphics
@testable import DjaySidebar
import S8Views
import XCTest

final class MainListTests: XCTestCase {
    private struct Built {
        let window: FakeNode
        let table: FakeNode
        let rows: [FakeNode]
    }

    private func musicRow(_ title: String, artist: String, time: String, top: Int) -> FakeNode {
        FakeNode("AXRow", frame: CGRect(x: 400, y: top, width: 900, height: 40), children: [
            FakeNode("AXCell", children: [
                Tree.text(title, left: 410, top: top, width: 300),
                Tree.text(artist, left: 410, top: top + 14, width: 300),
                Tree.text(time, left: 1200, top: top + 14, width: 40)
            ])
        ])
    }

    /// The sidebar library tree plus a main table to its right, optionally focused.
    private func build(focused: Bool, selected: Int? = nil, extra: [FakeNode] = []) -> Built {
        let sidebar = Tree.library(selected: 0)
        sidebar.table.frame = CGRect(x: 10, y: 190, width: 300, height: 400)
        sidebar.table.strings["AXFocused"] = focused ? "0" : "1"
        let placeholder = FakeNode("AXRow", frame: CGRect(x: 400, y: 100, width: 900, height: 20), children: [
            Tree.text("Drop songs here", left: 410, top: 100)
        ])
        let rows = [
            musicRow("Alpha", artist: "A", time: "03:00", top: 200),
            musicRow("Beta", artist: "B", time: "04:00", top: 240),
            musicRow("Beta", artist: "B", time: "04:00", top: 280),
            musicRow("Gamma", artist: "G", time: "05:00", top: 320)
        ]
        if let selected {
            rows[selected].isSelected = true
        }
        let table = FakeNode(
            "AXTable", frame: CGRect(x: 400, y: 190, width: 900, height: 500),
            strings: ["AXTitle": "Playlist", "AXFocused": focused ? "1" : "0"], children: [placeholder] + rows + extra
        )
        let pane = FakeNode("AXSplitGroup", children: [FakeNode("AXScrollArea", children: [table])])
        sidebar.window.children.append(pane)
        return Built(window: sidebar.window, table: table, rows: rows)
    }

    private func list(_ built: Built) -> DjayMainList {
        DjayMainList(root: FakeRoot(built.window))
    }

    func testReadsOnlyMusicRowsOfFocusedMainTableNotSidebar() {
        let built = build(focused: true, selected: 2)
        guard case let .snapshot(snapshot) = list(built).read() else { return XCTFail("expected snapshot") }
        XCTAssertEqual(snapshot.rows.map(\.title), ["Alpha", "Beta", "Beta", "Gamma"])
        XCTAssertEqual(snapshot.selectedRowIndex, 2)
        XCTAssertEqual(snapshot.heading, "Playlist")
        XCTAssertEqual(snapshot.rows.first?.artist, "A")
        XCTAssertEqual(snapshot.rows.first?.time, "03:00")
    }

    func testUnfocusedMainTableReadsAsNotFocusedAndNeverMoves() {
        let built = build(focused: false, selected: 0)
        let reader = list(built)
        XCTAssertEqual(reader.read(), .notFocused)
        XCTAssertFalse(reader.moveSelection(by: 1))
        XCTAssertTrue(built.table.selectedRows.isEmpty)
        XCTAssertTrue(built.rows[0].isSelected)
    }

    func testNoTableAndNoWindowAreNotFound() {
        XCTAssertEqual(DjayMainList(root: FakeRoot(nil)).read(), .notFound)
        XCTAssertEqual(DjayMainList(root: FakeRoot(Tree.library().window)).read(), .notFound)
        XCTAssertFalse(DjayMainList(root: FakeRoot(nil)).moveSelection(by: 1))
    }

    func testTwoFocusedTablesAreAmbiguousNotGuessed() {
        let built = build(focused: true)
        let second = FakeNode(
            "AXTable", frame: CGRect(x: 400, y: 700, width: 900, height: 200), strings: ["AXFocused": "1"],
            children: [musicRow("Other", artist: "O", time: "01:00", top: 710)]
        )
        built.window.children.append(FakeNode("AXSplitGroup", children: [FakeNode("AXScrollArea", children: [second])]))
        XCTAssertEqual(list(built).read(), .notFocused)
    }

    func testMoveSelectsMusicRowsAndClampsAtEnds() {
        let built = build(focused: true, selected: 1)
        let reader = list(built)
        XCTAssertTrue(reader.moveSelection(by: 2))
        XCTAssertTrue(built.rows[3].isSelected)
        XCTAssertTrue(reader.moveSelection(by: 50))
        XCTAssertTrue(built.rows[3].isSelected, "already at the end")
        XCTAssertTrue(reader.moveSelection(by: -100))
        XCTAssertTrue(built.rows[0].isSelected)
        XCTAssertFalse(reader.moveSelection(by: 0))
    }

    func testDuplicateTitlesAreSelectedByPositionNotTitle() {
        let built = build(focused: true, selected: 0)
        XCTAssertTrue(list(built).moveSelection(by: 2))
        XCTAssertTrue(built.rows[2].isSelected)
        XCTAssertFalse(built.rows[1].isSelected)
    }

    func testRowWithoutPairedTextIsNotMusicAndNeverSelected() {
        let folder = FakeNode("AXRow", frame: CGRect(x: 400, y: 600, width: 900, height: 40), children: [
            Tree.text("Some Folder", left: 410, top: 600)
        ])
        let built = build(focused: true, selected: 3, extra: [folder])
        XCTAssertTrue(list(built).moveSelection(by: 5))
        XCTAssertFalse(folder.isSelected)
        XCTAssertTrue(built.rows[3].isSelected)
    }

    func testSelectedRowFocusCountsWhenTableDoesNotReportIt() {
        let built = build(focused: false, selected: 1)
        built.rows[1].strings["AXFocused"] = "1"
        guard case .snapshot = list(built).read() else { return XCTFail("expected snapshot") }
    }
}
