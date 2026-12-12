@testable import DjaySidebar
import S8Views
import XCTest

final class RecordedSidebarTests: XCTestCase {
    func testDjay6SnapshotsMatchRecordedViews() throws {
        let views = [
            "library", "library-collection", "queue", "match", "match-empty", "session",
            "info", "info-related", "info-video", "closed"
        ]
        for name in views {
            let fixture = try load(name)
            let snapshot = controller(FakeRoot(fixture.window)).snapshot()
            XCTAssertEqual(snapshot, fixture.snapshot, name)
        }
    }

    func testDjay6LibraryPressAndSelectionUseTheWrappedTable() throws {
        let queue = try load("queue")
        let library = try load("library-collection")
        let root = FakeRoot(queue.window)
        let button = try XCTUnwrap(find(in: queue.window) { $0.string("AXDescription") == "Library" })
        button.onPress = {
            root.node = library.window
            return false // djay can switch content even when AXPress reports an error.
        }
        let sidebar = controller(root)
        XCTAssertTrue(sidebar.pressTab(index: 0))
        XCTAssertEqual(sidebar.snapshot().selectedRowIndex, 1)
        XCTAssertTrue(sidebar.moveSelection(by: -1))
        let after = sidebar.snapshot()
        XCTAssertEqual(after.selectedRowIndex, 0)
        XCTAssertEqual(after.rows.first?.title, "Diwali")
        XCTAssertFalse(after.rows.dropFirst().contains(where: \.selected))
    }

    func testDjay6AllMusicSelectionCanReverseAtTheEndOfTheList() throws {
        let library = try load("library-collection")
        let table = try XCTUnwrap(find(in: library.window) { $0.string("AXTitle") == "Playlist" })
        let sidebar = controller(FakeRoot(library.window))
        XCTAssertTrue(sidebar.moveSelection(by: 100))
        XCTAssertEqual(sidebar.snapshot().rows.last?.title, "Soma")
        XCTAssertEqual(sidebar.snapshot().selectedRowIndex, 11)
        table.selectedRows.removeAll()

        XCTAssertTrue(sidebar.moveSelection(by: 1))
        XCTAssertTrue(table.selectedRows.isEmpty, "a step beyond the end must not rewrite the selection")
        XCTAssertTrue(sidebar.moveSelection(by: -1))
        XCTAssertEqual(sidebar.snapshot().selectedRowIndex, 10)
        XCTAssertTrue(sidebar.moveSelection(by: 1))
        XCTAssertEqual(sidebar.snapshot().selectedRowIndex, 11)
    }

    func testDjay6InfoAndRelatedPressUseTheirOwnButtons() throws {
        let info = try load("info")
        let related = try load("info-related")
        let root = FakeRoot(info.window)
        let sidebar = controller(root)
        let toRelated = try XCTUnwrap(find(in: info.window) { $0.string("AXTitle") == "Related" })
        let toInfo = try XCTUnwrap(find(in: related.window) { $0.string("AXTitle") == "Info" })
        toRelated.onPress = {
            root.node = related.window
            return true
        }
        toInfo.onPress = {
            root.node = info.window
            return true
        }
        XCTAssertTrue(sidebar.pressSubtab(index: 1))
        XCTAssertEqual(sidebar.snapshot().selectedSubtabID, "related")
        XCTAssertTrue(sidebar.pressSubtab(index: 0))
        XCTAssertEqual(sidebar.snapshot().selectedSubtabID, "info")
    }

    private func controller(_ root: FakeRoot) -> DjaySidebar {
        DjaySidebar(root: root, settle: { $0() })
    }

    private func find(in node: FakeNode, where predicate: (FakeNode) -> Bool) -> FakeNode? {
        if predicate(node) {
            return node
        }
        for case let child as FakeNode in node.children {
            if let match = find(in: child, where: predicate) {
                return match
            }
        }
        return nil
    }

    private func load(_ name: String) throws -> (window: FakeNode, snapshot: SidebarSnapshot) {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        let fixture = try XCTUnwrap(object as? [String: Any])
        let treeData = try JSONSerialization.data(withJSONObject: XCTUnwrap(fixture["tree"]))
        let snapshotData = try JSONSerialization.data(withJSONObject: XCTUnwrap(fixture["snapshot"]))
        let tree = try JSONDecoder().decode(RecordedNode.self, from: treeData)
        return try (tree.makeNode(), SidebarSnapshot.decode(snapshotData))
    }
}

private struct RecordedNode: Decodable {
    let role: String
    let frame: [CGFloat]
    let strings: [String: String]?
    let selected: Bool?
    let children: [RecordedNode]?

    func makeNode() -> FakeNode {
        let node = FakeNode(
            role, frame: CGRect(x: frame[0], y: frame[1], width: frame[2], height: frame[3]),
            strings: strings ?? [:], children: children?.map { $0.makeNode() } ?? []
        )
        node.isSelected = selected ?? false
        return node
    }
}
