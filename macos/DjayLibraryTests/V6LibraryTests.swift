@testable import DjayLibrary
import XCTest

final class V6LibraryTests: XCTestCase {
    private let trackID = "fixture-track"

    /// Re-encoded from the field and tag shapes in copied 6.0.2 libraries:
    /// mini analysis, cues, history and native playlist membership; M1 queue.
    /// All values, identities and the Model 4 vector are synthetic.
    private func fixture() throws -> [String: [FixtureRow]] {
        try JSONDecoder().decode([String: [FixtureRow]].self, from: Data(contentsOf: Fixtures.url("v6-library")))
    }

    func testTrackSenseFieldsDecodeAlongsideTheScalarKey() throws {
        let collections = try Fixtures.collections(fixture())
        let analysis = try XCTUnwrap(collections["mediaItemAnalyzedData"]?.first?.value)
        XCTAssertEqual(analysis["keySignatureIndex"]?.intValue, 19)
        XCTAssertEqual(analysis["keySignatureIndices"]?.listValue, [.int(19)])
        XCTAssertEqual(analysis["isStraightGrid"], .bool(true))
    }

    func testLoadV6TracksCuesAndLibraryMemberships() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("djay-v6-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let database = directory.appendingPathComponent("MediaLibrary.db")
        try Fixtures.writeDatabase(fixture(), to: database)

        let snapshot = try DjayLibrarySnapshot.load(databaseURL: database)
        let track = try XCTUnwrap(snapshot.track(id: trackID))
        XCTAssertEqual(track.title, "Fixture Track")
        XCTAssertEqual(track.bpm, 123.5)
        XCTAssertEqual(track.key, "11A")
        let cues = snapshot.cuePoints(trackID: trackID)
        XCTAssertEqual(cues, [DjayCuePoint(time: 24, endTime: nil, name: nil, number: 7, storedColorHex: nil)])
        XCTAssertEqual(cues.first?.colorHex, "#00CCCC")

        let playlist = try XCTUnwrap(snapshot.playlist(id: "fixture-playlist"))
        XCTAssertEqual(snapshot.rootPlaylist?.childIDs, [playlist.id])
        XCTAssertEqual(snapshot.playlistTracks(playlist).map(\.id), [trackID])
        XCTAssertEqual(snapshot.queue.map(\.trackID), [trackID])
        let plays = snapshot.historySessions.flatMap(\.plays)
        XCTAssertEqual(plays.map(\.trackID), [trackID])
        XCTAssertEqual(plays.map(\.startTime), [Date(timeIntervalSinceReferenceDate: 124)])
    }
}
