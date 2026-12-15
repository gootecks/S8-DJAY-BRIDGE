@testable import DjayLibrary
import XCTest

final class DjaySavedCuesTests: XCTestCase {
    private func archiveRow(_ rowid: Int64, _ key: String, _ fields: [String: Any]) throws -> FixtureRow {
        let archive = try PropertyListSerialization.data(
            fromPropertyList: ["$objects": ["$null", fields] as [Any]], format: .binary, options: 0
        )
        return FixtureRow(rowid: rowid, key: key, data: archive.base64EncodedString())
    }

    private func load(_ library: [String: [FixtureRow]], trackIDs: Set<String>) throws -> [String: DjaySavedCues] {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("djay-cues-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let database = directory.appendingPathComponent("MediaLibrary.db")
        try Fixtures.writeDatabase(library, to: database)
        return try DjaySavedCues.load(databaseURL: database, trackIDs: trackIDs)
    }

    func testLoadsOnlyExactIDsAndKeepsRawCueColours() throws {
        let trackID = "test_'%"
        let cues: [[String: Any]] = [
            ["time": 10, "number": 7, "color": "#12ABcd"],
            ["time": 2, "number": 7],
            ["time": -1, "number": 1, "color": "#001122"]
        ]
        let library = try [
            "mediaItems": [
                archiveRow(1, trackID, ["titleID": ["duration": 90]]),
                archiveRow(2, "mismatch", ["duration": 80]),
                archiveRow(3, "unrequested", ["duration": 70])
            ],
            "mediaItemUserData": [
                archiveRow(4, trackID, ["cuePoints": cues, "sections": [["time": 5, "color": "#112233"]]]),
                archiveRow(5, "MISMATCH", ["cuePoints": cues]),
                archiveRow(6, "unrequested", ["cuePoints": cues])
            ]
        ]
        let saved = try load(library, trackIDs: [trackID, "mismatch"])
        XCTAssertEqual(Set(saved.keys), [trackID, "mismatch"])
        let match = try XCTUnwrap(saved[trackID])
        XCTAssertEqual(match.duration, 90)
        XCTAssertEqual(match.points.map(\.time), [2, 10])
        XCTAssertEqual(match.points.map(\.storedColorHex), [nil, "#12ABcd"])
        XCTAssertEqual(match.points.map(\.colorHex), ["#00CCCC", "#12ABcd"])
        XCTAssertEqual(saved["mismatch"]?.points, [])
    }

    func testSkipsUnsafeIDsAndMissingOrInvalidDurations() throws {
        let library = try [
            "mediaItems": [
                archiveRow(1, "track", ["duration": 120]),
                archiveRow(2, "", ["duration": 120]),
                archiveRow(3, "no-duration", ["title": "No duration"]),
                archiveRow(4, "negative", ["duration": -1]),
                archiveRow(5, "zero", ["duration": 0]),
                archiveRow(6, "infinite", ["duration": Double.infinity])
            ],
            "mediaItemUserData": [
                archiveRow(7, "missing", ["cuePoints": [["time": 8, "color": "#445566"]]])
            ]
        ]
        let requested: Set = [
            "track", "track\0suffix", "", "no-duration", "negative", "zero", "infinite", "missing"
        ]
        let saved = try load(library, trackIDs: requested)
        XCTAssertEqual(saved, ["track": DjaySavedCues(duration: 120, points: [])])
    }
}
