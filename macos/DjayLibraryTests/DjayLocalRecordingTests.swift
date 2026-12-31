@testable import DjayLibrary
import XCTest

final class DjayLocalRecordingTests: XCTestCase {
    private func archiveRow(_ rowid: Int64, _ key: String, _ fields: [String: Any]) throws -> FixtureRow {
        let archive = try PropertyListSerialization.data(
            fromPropertyList: ["$objects": ["$null", fields] as [Any]], format: .binary, options: 0
        )
        return FixtureRow(rowid: rowid, key: key, data: archive.base64EncodedString())
    }

    private func withDatabase(
        _ library: [String: [FixtureRow]], _ use: (URL) throws -> Void
    ) throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("djay-location-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let database = directory.appendingPathComponent("MediaLibrary.db")
        try Fixtures.writeDatabase(library, to: database)
        try use(database)
    }

    func testOnlyExactItemCanUseUniqueLocationAlias() throws {
        let library = try [
            "mediaItems": [
                archiveRow(1, "on-air", ["title": "Same title"]),
                archiveRow(2, "other", ["title": "Same title"])
            ],
            "mediaItemAnalyzedData": [archiveRow(3, "on-air", ["titleID": ["uuid": "embedded-id"]])],
            "localMediaItemLocations": [
                archiveRow(4, "local-key", [
                    "titleID": ["uuid": "embedded-id"], "sourceURIs": ["file:///Music/On%20Air.m4a"]
                ]),
                archiveRow(5, "other", ["sourceURIs": ["file:///Music/Other.m4a"]])
            ]
        ]
        try withDatabase(library) { database in
            func lookup(_ id: String) throws -> URL? {
                try DjayLibrarySnapshot.localRecording(databaseURL: database, trackID: id)
            }
            XCTAssertEqual(try lookup("on-air")?.path, "/Music/On Air.m4a")
            XCTAssertNil(try lookup("ON-AIR"))
            XCTAssertNil(try lookup("Same title"))
            XCTAssertNil(try lookup("embedded-id"))
            XCTAssertNil(try lookup("on-air\0other"))
        }
    }

    func testSharedAndConflictingLocationsDoNotIdentifyARecording() throws {
        let library = try [
            "mediaItems": [
                archiveRow(1, "conflict", ["titleID": ["uuid": "conflict-alias"]]),
                archiveRow(2, "first", ["titleID": ["uuid": "shared"]]),
                archiveRow(3, "second", ["titleID": ["uuid": "shared"]]),
                archiveRow(4, "remote", ["title": "Remote"])
            ],
            "localMediaItemLocations": [
                archiveRow(5, "conflict", ["sourceURIs": ["file:///Music/First.m4a"]]),
                archiveRow(6, "shared", ["sourceURIs": ["file:///Music/Shared.m4a"]])
            ],
            "globalMediaItemLocations": [
                archiveRow(7, "conflict-alias", ["sourceURIs": ["file:///Music/Second.m4a"]]),
                archiveRow(8, "remote", ["sourceURIs": ["file://remote-host/Music/First.m4a"]])
            ]
        ]
        try withDatabase(library) { database in
            let snapshot = try DjayLibrarySnapshot.load(databaseURL: database)
            for id in ["conflict", "first", "second", "remote"] {
                XCTAssertNil(try DjayLibrarySnapshot.localRecording(databaseURL: database, trackID: id))
                XCTAssertNil(snapshot.track(id: id)?.unambiguousLocalRecording)
            }
        }
    }
}
