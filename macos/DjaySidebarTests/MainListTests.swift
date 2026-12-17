import CoreGraphics
@testable import DjaySidebar
import S8Views
import XCTest

final class MainListTests: XCTestCase {
    private struct Built {
        let root: FakeRoot
        let main: FakeNode
        let sidebar: FakeNode
        let rows: [FakeNode]
        let placeholder: FakeNode

        var reader: DjayMainList {
            DjayMainList(root: root)
        }
    }

    private func cell(index: Int, text: String) -> FakeNode {
        let cell = FakeNode("AXCell", children: [Tree.text(text, left: 400 + index * 40, top: 240)])
        cell.columnIndex = index
        return cell
    }

    private func musicRow(_ title: String, artist: String) -> FakeNode {
        // Backing column order, cell order and text coordinates are independent.
        FakeNode("AXRow", children: [
            cell(index: 4, text: title),
            cell(index: 6, text: "SOMA"),
            cell(index: 2, text: artist),
            cell(index: 10, text: "6A"),
            cell(index: 9, text: "140"),
            cell(index: 8, text: "03:24")
        ])
    }

    private func librarySplit(_ table: FakeNode) -> FakeNode {
        let navigation = FakeNode("AXScrollArea", children: [FakeNode("AXOutline")])
        let viewport = FakeNode(
            "AXScrollArea", frame: CGRect(x: 400, y: 190, width: 500, height: 200), children: [table]
        )
        return FakeNode("AXSplitGroup", children: [navigation, viewport])
    }

    private func build(selected: Int? = nil) -> Built {
        let sidebar = Tree.library(selected: 0)
        let rows = [
            musicRow("Alpha", artist: "A"), musicRow("Beta", artist: "B"),
            musicRow("Beta", artist: "B"), musicRow("Gamma", artist: "G")
        ]
        let placeholder = FakeNode("AXRow", children: [cell(index: 4, text: "Drop songs here")])
        let main = FakeNode(
            "AXTable", frame: CGRect(x: 390, y: 170, width: 900, height: 500),
            strings: ["AXTitle": "Playlist", "AXFocused": "0"], children: [rows[1], rows[2]]
        )
        let columnIDs = ["flags", "artist", "name", "album", "duration", "bpm", "key"]
        let indexes = [0, 2, 4, 6, 8, 9, 10]
        let columns = zip(columnIDs, indexes).map { id, index in
            FakeNode("AXColumn", strings: ["AXIdentifier": id, "AXIndex": String(index)])
        }
        main.elementLists["AXColumns"] = columns
        main.elementLists["AXRows"] = [rows[0], rows[1], placeholder, rows[2], rows[3]]
        main.elementLists["AXSelectedRows"] = selected.map { [rows[$0]] } ?? []
        // Sidebar can also say "Playlist" and expose a track schema. Its actual viewport
        // overlaps the document view, not the main viewport.
        sidebar.table.strings["AXTitle"] = "Playlist"
        sidebar.table.elementLists["AXColumns"] = columns
        let sidebarSplit = (sidebar.window.children.first as? FakeNode)?.children.first as? FakeNode
        sidebarSplit?.children.append(FakeNode("AXScrollArea", children: [FakeNode("AXOutline")]))
        let sidebarScroll = sidebarSplit?.children.first { $0.role == "AXScrollArea" } as? FakeNode
        sidebarScroll?.frame.size.width = 390
        sidebar.window.children.append(librarySplit(main))
        let root = FakeRoot(sidebar.window)
        root.focus = main
        return Built(root: root, main: main, sidebar: sidebar.table, rows: rows, placeholder: placeholder)
    }

    func testReadsFocusedDocumentDespiteOverlappingSidebarAndFalseFocusFlag() throws {
        let built = build(selected: 2)
        // AXSelectedRows is authoritative, even if row flags and AXChildren disagree.
        built.rows[0].isSelected = true
        guard case let .snapshot(snapshot) = built.reader.read() else { return XCTFail("expected snapshot") }
        XCTAssertEqual(snapshot.rows.map(\.title), ["Alpha", "Beta", "Beta", "Gamma"])
        XCTAssertEqual(snapshot.selectedRowIndex, 2)
        let row = try XCTUnwrap(snapshot.rows.first)
        XCTAssertEqual(row.artist, "A")
        XCTAssertEqual(row.time, "03:24")
        XCTAssertEqual(row.bpm, "140")
        XCTAssertEqual(row.key, "6A")
    }

    func testFocusedSidebarIsNotMainListEvenWithSameSchema() {
        let built = build(selected: 0)
        let reader = built.reader
        _ = reader.read()
        built.root.focus = built.sidebar
        XCTAssertFalse(reader.moveSelection(by: 1))
        XCTAssertEqual(reader.read(), .notFocused)
        XCTAssertTrue(built.sidebar.selectedRows.isEmpty)
        XCTAssertTrue(built.main.selectedRows.isEmpty)
    }

    func testFocusedUnrelatedPlaylistTableIsNotMainList() throws {
        let built = build(selected: 0)
        let unrelated = FakeNode("AXTable", strings: ["AXTitle": "Playlist", "AXFocused": "1"])
        unrelated.elementLists = built.main.elementLists
        let window = try XCTUnwrap(built.root.node as? FakeNode)
        window.children.append(FakeNode("AXScrollArea", children: [unrelated]))
        let reader = built.reader
        _ = reader.read()
        built.root.focus = unrelated
        XCTAssertFalse(reader.moveSelection(by: 1))
        XCTAssertEqual(reader.read(), .notFocused)
        XCTAssertTrue(unrelated.selectedRows.isEmpty)
    }

    func testNoTableAndNoWindowAreNotFound() {
        XCTAssertEqual(DjayMainList(root: FakeRoot(nil)).read(), .notFound)
        XCTAssertEqual(DjayMainList(root: FakeRoot(Tree.library().window)).read(), .notFound)
    }

    func testTwoMainListCandidatesAreAmbiguousNotGuessed() throws {
        let built = build(selected: 0)
        let second = FakeNode("AXTable")
        second.elementLists = built.main.elementLists
        let window = try XCTUnwrap(built.root.node as? FakeNode)
        let reader = built.reader
        _ = reader.read()
        window.children.append(librarySplit(second))
        XCTAssertFalse(reader.moveSelection(by: 1))
        XCTAssertEqual(reader.read(), .notFocused)
    }

    func testSelectionRefreshFollowsDuplicateAcrossPlaceholderButRejectsReorderedRows() {
        let built = build(selected: 1)
        let reader = built.reader
        XCTAssertNil(reader.readSelection())
        _ = reader.read()
        built.main.elementLists["AXSelectedRows"] = [built.rows[2]]
        XCTAssertEqual(reader.readSelection(), 2)
        built.main.elementLists["AXRows"]?.swapAt(1, 3)
        XCTAssertNil(reader.readSelection())
        _ = reader.read()
        XCTAssertEqual(reader.readSelection(), 1)
        built.rows[2].children = musicRow("Replaced", artist: "Other").children
        XCTAssertNil(reader.readSelection())
        XCTAssertTrue(built.main.selectedRows.isEmpty)
    }

    func testSelectionRefreshRejectsAmbiguityFocusLossAndStaleReads() {
        let built = build(selected: 0)
        let reader = built.reader
        _ = reader.read()
        for selection in [[], [built.placeholder], [built.rows[1], built.rows[2]], [musicRow("Alpha", artist: "A")]] {
            built.main.elementLists["AXSelectedRows"] = selection
            XCTAssertNil(reader.readSelection())
        }
        built.main.elementLists["AXSelectedRows"] = [built.rows[1]]
        built.root.focus = built.sidebar
        XCTAssertNil(reader.readSelection())
        XCTAssertEqual(reader.read(), .notFocused)
        built.root.focus = built.main
        XCTAssertNil(reader.readSelection())
    }

    func testRefusalTitleReadsOnlyTheSingleSelectedTrackInTheFocusedMainList() {
        let built = build(selected: 0)
        let reader = built.reader
        XCTAssertEqual(reader.selectedTitle(), "Alpha")
        built.main.elementLists["AXSelectedRows"] = [built.rows[3]]
        XCTAssertEqual(reader.selectedTitle(), "Gamma")
        built.main.elementLists["AXSelectedRows"] = [built.placeholder]
        XCTAssertNil(reader.selectedTitle())
        built.main.elementLists["AXSelectedRows"] = [built.rows[0], built.rows[3]]
        XCTAssertNil(reader.selectedTitle())
        built.root.focus = built.sidebar
        built.main.elementLists["AXSelectedRows"] = [built.rows[0]]
        XCTAssertNil(reader.selectedTitle())
    }

    func testMovesByBulkRowHandleAcrossPlaceholderAndDuplicateTitle() {
        let built = build(selected: 1)
        let reader = built.reader
        _ = reader.read()
        XCTAssertTrue(reader.moveSelection(by: 1))
        XCTAssertTrue(built.main.selectedRows.first === built.rows[2])
        _ = reader.read()
        XCTAssertTrue(reader.moveSelection(by: Int.max))
        XCTAssertTrue(built.main.selectedRows.first === built.rows[3])
        _ = reader.read()
        XCTAssertTrue(reader.moveSelection(by: Int.min))
        XCTAssertTrue(built.main.selectedRows.first === built.rows[0])
        XCTAssertFalse(reader.moveSelection(by: 0))
    }

    func testDoesNotMoveWithoutExactlyOneVerifiedSelectedTrack() {
        let built = build()
        let reader = built.reader
        for selection in [[], [built.rows[0], built.rows[1]], [built.placeholder], [musicRow("Alpha", artist: "A")]] {
            built.main.elementLists["AXSelectedRows"] = selection
            _ = reader.read()
            XCTAssertFalse(reader.moveSelection(by: 1))
        }
        XCTAssertTrue(built.main.selectedRows.isEmpty)
    }

    func testAcceptsFocusedCellUnderMainTable() throws {
        let built = build(selected: 1)
        let cell = try XCTUnwrap(built.rows[1].children.first as? FakeNode)
        cell.parent = built.rows[1]
        built.rows[1].parent = built.main
        built.root.focus = cell
        guard case let .snapshot(snapshot) = built.reader.read() else { return XCTFail("expected snapshot") }
        XCTAssertEqual(snapshot.selectedRowIndex, 1)
    }

    func testDoesNotMoveIfDjayChangesFocusBeforeTheWrite() {
        let built = build(selected: 0)
        let main = built.main
        let sidebar = built.sidebar
        let reader = built.reader
        _ = reader.read()
        var currentFocus = main
        built.root.readFocus = {
            defer { currentFocus = sidebar }
            return currentFocus
        }
        XCTAssertFalse(reader.moveSelection(by: 1))
        XCTAssertTrue(main.selectedRows.isEmpty)
        XCTAssertTrue(sidebar.selectedRows.isEmpty)
    }

    func testRejectsReplacementTableWithIdenticalVisibleRowsAndSelection() throws {
        let built = build(selected: 1)
        let replacement = build(selected: 1)
        let reader = built.reader
        let snapshot = reader.read()
        let revision = try XCTUnwrap(reader.revision)
        let window = try XCTUnwrap(built.root.node as? FakeNode)
        window.children[window.children.count - 1] = librarySplit(replacement.main)
        built.root.focus = replacement.main

        XCTAssertFalse(reader.moveSelection(by: 1))
        XCTAssertTrue(built.main.selectedRows.isEmpty)
        XCTAssertTrue(replacement.main.selectedRows.isEmpty)
        XCTAssertEqual(reader.read(), snapshot)
        let replacementRevision = try XCTUnwrap(reader.revision)
        XCTAssertNotEqual(replacementRevision, revision)
        XCTAssertTrue(reader.moveSelection(by: 1), "only a new reading can authorize a turn on the replacement")
        XCTAssertTrue(replacement.main.selectedRows.first === replacement.rows[2])
    }

    func testRejectsReorderedDuplicateRowsAndMouseSelectionAfterReading() throws {
        let built = build(selected: 0)
        let reader = built.reader
        let snapshot = reader.read()
        let revision = try XCTUnwrap(reader.revision)
        built.main.elementLists["AXRows"]?.swapAt(1, 3)
        XCTAssertFalse(reader.moveSelection(by: 1))
        XCTAssertEqual(reader.read(), snapshot)
        let reordered = try XCTUnwrap(reader.revision)
        XCTAssertNotEqual(reordered, revision)

        built.main.elementLists["AXSelectedRows"] = [built.rows[2]]
        XCTAssertFalse(reader.moveSelection(by: 1))
        XCTAssertTrue(built.main.selectedRows.isEmpty)
        _ = reader.read()
        XCTAssertEqual(reader.revision, reordered)
        XCTAssertTrue(reader.moveSelection(by: 1))
        XCTAssertTrue(built.main.selectedRows.first === built.rows[1])
    }

    func testRejectsReusedDestinationHandleWithChangedTrack() {
        let built = build(selected: 0)
        let reader = built.reader
        _ = reader.read()
        built.rows[1].children = musicRow("Replacement", artist: "Different").children
        XCTAssertFalse(reader.moveSelection(by: 1))
        XCTAssertTrue(built.main.selectedRows.isEmpty)
    }
}
