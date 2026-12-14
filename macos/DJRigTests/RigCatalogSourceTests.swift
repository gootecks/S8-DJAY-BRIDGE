@testable import DjayLibrary
@testable import DJRig
import XCTest

final class RigCatalogSourceTests: XCTestCase {
    private func row(_ key: String, _ fields: [String: DjayValue]) -> CollectionRow {
        CollectionRow(rowid: 0, key: key, value: .object(className: nil, fields: fields))
    }

    func testFolderAndFavoritesPreserveDistinctCrateOccurrences() throws {
        let catalog = RigCatalog(snapshot: DjayLibrarySnapshot(collections: [
            "mediaItems": [row("track", ["title": .string("Recording")])],
            "mediaItemPlaylistItems": [row("item", ["mediaItemUUID": .string("track")])],
            "mediaItemPlaylists": [
                row(DjayLibrarySnapshot.rootPlaylistID, ["name": .string("Playlists")]),
                row("folder", [
                    "name": .string("Sets"), "type": .int(1), "childUUIDs": .list([.string("favorites")])
                ]),
                row("favorites", [
                    "name": .string("Favorites"), "itemUUIDs": .list([.string("item"), .string("item")])
                ]),
                row("other", [
                    "name": .string("Favorites"), "parentUUID": .string("folder"), "itemUUIDs": .list([.string("item")])
                ])
            ]
        ]))
        XCTAssertEqual(catalog.playlists.map(\.id), ["folder", "favorites", "other"])
        XCTAssertEqual(catalog.name(of: .playlist("folder")), "Sets")
        XCTAssertEqual(catalog.name(of: .playlist("favorites")), "Sets / Favorites")
        XCTAssertEqual(catalog.name(of: .playlist("other")), "Sets / Favorites (2)")
        XCTAssertEqual(catalog.entries(of: .playlist("favorites"))?.map(\.id), ["p:track", "p:track#2"])
        let folder = try XCTUnwrap(catalog.entries(of: .playlist("folder")))
        XCTAssertEqual(folder.map(\.track.id), ["track", "track", "track"])
        XCTAssertEqual(Set(folder.map(\.id)).count, 3)
    }
}
