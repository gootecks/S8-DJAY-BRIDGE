@testable import DjayLibrary
@testable import DJRig
import Foundation
import XCTest

extension RigBrowserTests {
    private func sourceCatalog(_ root: URL) -> RigCatalog {
        func row(_ id: String, _ fields: [String: DjayValue]) -> CollectionRow {
            CollectionRow(rowid: 0, key: id, value: .object(className: nil, fields: fields))
        }
        let ids = ["Dawn", "Night", "Offline", "Cloud", "Conflict"]
        let paths = ids.map { root.appendingPathComponent("Sets/\($0).wav").absoluteString }
        let locations = [[paths[0]], [paths[1]], [paths[2]], ["https://example.org/song"], [paths[0], paths[1]]]
        return RigCatalog(snapshot: DjayLibrarySnapshot(collections: [
            "mediaItems": ids.map { row($0, ["title": .string($0)]) },
            "localMediaItemLocations": zip(ids, locations).map { id, uris in
                row(id, ["sourceURIs": .list(uris.map(DjayValue.string))])
            },
            "mediaItemPlaylistItems": ids.map { row($0, ["mediaItemUUID": .string($0)]) },
            "mediaItemPlaylists": [
                row("first", ["name": .string("Favorites"), "itemUUIDs": .list([.string("Night"), .string("Dawn")])]),
                row("second", ["name": .string(" FAVOURITES "), "itemUUIDs": .list([.string("Night")])]),
                row("other", ["name": .string("Not Favorites"), "itemUUIDs": .list([.string("Cloud")])])
            ]
        ]))
    }

    func testSnapshotFolderAndFavoriteSelectionsStayPrivateAndBrowseOnly() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let folder = root.appendingPathComponent("Sets", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["Dawn", "Night"] {
            try Data([1]).write(to: folder.appendingPathComponent("\(name).wav"))
        }
        let catalog = sourceCatalog(root)
        let left = await loaded(catalog, window: 2)
        let right = await loaded(catalog, window: 2)
        let files = try BrowserSource.myFiles(XCTUnwrap(catalog.files.folders.first))
        XCTAssertTrue(left.sources.contains(files))
        left.select(files)
        right.select(files)
        XCTAssertEqual(titles(left.list(for: .browser)), ["Dawn", "Night"])
        XCTAssertEqual(left.list(for: .browser).message, "Browse only · 1 unreadable")
        left.move(1, on: .browser)
        XCTAssertEqual(selectedID(right.list(for: .browser)), "Dawn")
        right.setPresentation(on: .coach, active: true)
        left.select(.favorites)
        left.move(2, on: .browser)
        let previous = left.list(for: .browser)
        XCTAssertEqual(selectedID(previous), "fav:6:second:p:Night")
        XCTAssertFalse(left.canChooseAnnouncementCrate)
        XCTAssertFalse(left.allowsProtectedSource(on: 3))
        left.preview("Dawn", at: \.query)
        XCTAssertEqual(titles(left.list(for: .browser)), ["Dawn"])
        left.select(files)
        left.move(-1, on: .browser)
        left.cancelSearch()
        XCTAssertEqual(left.list(for: .browser), previous)
        left.select(files)
        XCTAssertEqual(selectedID(left.list(for: .browser)), "Night")
        XCTAssertNil(left.displayedLocalTrack(occurrence: "Night", on: 1))
        XCTAssertFalse(left.canChooseAnnouncementCrate)
        XCTAssertEqual(right.focusPage, .coach)
        XCTAssertEqual(selectedID(right.list(for: .browser)), "Dawn")
    }

    func testFolderLossAndReturnKeepTheAnchorWithoutFallingBackToLibrary() async {
        let url = URL(fileURLWithPath: #filePath)
        let first = BrowserTrack(id: "one", title: "Same", localRecording: url)
        let second = BrowserTrack(id: "two", title: "Same", localRecording: url)
        let box = RigBrowserTestBox(catalog([first, second]))
        let panel = browser(box)
        await panel.reload().value
        let folder = BrowserSource.myFiles(url.deletingLastPathComponent())
        panel.select(folder)
        panel.move(1, on: .browser)
        box.value = catalog([track("unrelated", "Same")])
        await panel.reload().value
        XCTAssertEqual(panel.source, folder)
        XCTAssertTrue(panel.sources.contains(folder))
        XCTAssertEqual(panel.list(for: .browser).message, "Folder no longer in the library.")
        XCTAssertFalse(panel.canAddSelection)
        box.value = catalog([second, first])
        await panel.reload().value
        XCTAssertEqual(selectedID(panel.list(for: .browser)), "two")
    }

    func testUnavailableSourcesHaveReasonsAndNeverSearchOrLoad() async {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let panel = await loaded(sourceCatalog(missing))
        panel.select(.myFiles(nil))
        XCTAssertTrue(panel.status.contains("No readable files"))
        XCTAssertFalse(panel.canSearchSource)
        for service in OnlineCatalog.allCases {
            panel.select(.unsupported(service))
            let list = panel.list(for: .browser)
            XCTAssertTrue(list.source.contains(service.rawValue))
            XCTAssertTrue(list.source.contains("unsupported"))
            XCTAssertTrue(list.message?.contains("Search and load in djay") == true)
            XCTAssertTrue(list.rows.isEmpty)
            XCTAssertFalse(panel.canAddSelection)
            XCTAssertFalse(panel.allowsProtectedSource(on: 1))
            panel.preview("Night", at: \.query)
            XCTAssertFalse(panel.isSearching)
        }
        let empty = await loaded(.empty)
        empty.select(.favorites)
        XCTAssertTrue(empty.status.contains("No Favorites"))
        empty.select(.myFiles(nil))
        XCTAssertTrue(empty.status.contains("No unique local file paths"))
    }
}
