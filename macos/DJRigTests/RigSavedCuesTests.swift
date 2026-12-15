@testable import DjayLibrary
@testable import DJRig
import S8Views
import XCTest

@MainActor
final class RigSavedCuesTests: XCTestCase {
    private func cueDatabase() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("MediaLibrary.db")
        try Data().write(to: url)
        return url
    }

    private nonisolated static func savedMarkers(color: String = "#F042B3") -> DjaySavedCues {
        let user = DjayValue.object(className: nil, fields: [
            "cuePoints": .list([
                .object(className: "ADCCuePoint", fields: ["time": .double(51.428), "number": .int(7)]),
                .object(className: "ADCCuePoint", fields: ["time": .double(96), "comment": .string("Break")]),
                .object(className: "ADCCuePoint", fields: ["time": .double(180), "color": .string(color)])
            ])
        ])
        return DjaySavedCues(duration: 300, points: DjayLibrarySnapshot.makeCuePoints(user))
    }

    private func cueReading(
        track: String? = "recording", generation: UInt64 = 1, session: String = rigSession, duration: Double = 300
    ) -> RigReadout {
        let reading = RigDeckReading(
            loadGeneration: generation, observationAgeMilliseconds: 50, hasLoadedTrack: true,
            observedPlaying: false, trackID: track
        )
        return RigReadout(
            health: "Live", decks: [3: DeckSnapshot(deck: 3, title: "Same title", elapsed: 80, duration: duration)],
            source: RigSourceReading(sessionId: session, state: .receiving, observationAgeMilliseconds: 20),
            deckReadings: [3: reading]
        )
    }

    func testOnlyCurrentResolvedLoadGetsSavedColorsAndBothDeckViewsLoseThemOnRevocation() async throws {
        let saved = try RigSavedCues(url: cueDatabase()) { _, ids in
            ids.contains("recording") ? ["recording": Self.savedMarkers()] : [:]
        }
        let feed = FakeRigFeed()
        let session = RigSession(feed: feed, savedCues: saved)
        session.start()
        let selection = RigSelection(left: 3, right: 4)
        feed.readout = cueReading()
        let timing = session.sample(running: true, selection: selection)
        XCTAssertEqual(timing.decks[3]?.elapsed, 80)
        XCTAssertEqual(timing.decks[3]?.cues, [])
        await saved.settle()
        let marked = session.sample(running: true, selection: selection)
        let cues = try XCTUnwrap(marked.decks[3]?.cues)
        XCTAssertEqual(cues.map(\.time), [51.428, 96, 180])
        XCTAssertEqual(cues.map(\.color), [nil, nil, "#F042B3"])
        XCTAssertEqual(session.selectedPanelPair?.left.cues, cues)

        feed.readout = cueReading(duration: 301)
        XCTAssertEqual(session.sample(running: true, selection: selection).decks[3]?.cues, [])
        feed.readout = cueReading(track: nil)
        let revoked = session.sample(running: true, selection: selection)
        XCTAssertEqual(revoked.decks[3]?.cues, [])
        try compareCueFrames(marked, revoked)

        for changed in [cueReading(generation: 2), cueReading(session: otherRigSession), cueReading(track: "other")] {
            feed.readout = cueReading()
            _ = session.sample(running: false, selection: selection)
            await saved.settle()
            XCTAssertEqual(session.sample(running: false, selection: selection).decks[3]?.cues, cues)
            feed.readout = changed
            XCTAssertEqual(session.sample(running: false, selection: selection).decks[3]?.cues, [])
            await saved.settle()
        }
        XCTAssertEqual(session.sample(running: false, selection: selection).decks[3]?.cues, [])
    }

    private func compareCueFrames(_ marked: RigReadout, _ revoked: RigReadout) throws {
        let suite = "RigSavedCuesTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let workspace = RigWorkspace(defaults: defaults, waveforms: RigWaveforms(cache: nil))
        workspace.physical(3, on: .left)
        for mode in [RigDeckMode.standard, .waveform] {
            workspace.layoutDocument.layout.deckMode = mode
            workspace.observe(marked)
            let visible = try captureWorkspace(workspace, decks: marked.decks)
            workspace.observe(revoked)
            let hidden = try captureWorkspace(workspace, decks: revoked.decks)
            XCTAssertNotEqual(visible[.left]?.digest, hidden[.left]?.digest)
            XCTAssertEqual(visible[.right]?.digest, hidden[.right]?.digest)
            if let path = ProcessInfo.processInfo.environment["RIG_WORKSPACE_CAPTURE"], !path.isEmpty {
                let folder = URL(fileURLWithPath: path, isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let file = folder.appendingPathComponent("saved-cues-\(mode.rawValue).png")
                XCTAssertTrue(try XCTUnwrap(visible[.left]).bitmap.writePNG(to: file))
            }
        }
    }

    func testCueRefreshTracksWALChangesAndDropsResultsAfterRestartOrLostLibrary() async throws {
        let url = try cueDatabase()
        let wal = URL(fileURLWithPath: url.path + "-wal")
        let saved = RigSavedCues(url: url) { _, _ in
            let changed = FileManager.default.fileExists(atPath: wal.path)
            return ["recording": Self.savedMarkers(color: changed ? "#111111" : "#222222")]
        }
        let live = cueReading()
        saved.observe(live, now: 0)
        saved.observe(cueReading(track: nil), now: 1)
        await saved.settle()
        XCTAssertTrue(saved.points(for: 3, duration: 300).isEmpty)
        saved.observe(live, now: 2)
        await saved.settle()
        XCTAssertEqual(saved.points(for: 3, duration: 300).last?.color, "#222222")
        try Data([1]).write(to: wal)
        saved.observe(live, now: 4)
        await saved.settle()
        XCTAssertEqual(saved.points(for: 3, duration: 300).last?.color, "#111111")
        saved.reset()
        XCTAssertTrue(saved.points(for: 3, duration: 300).isEmpty)
        saved.observe(live, now: 5)
        await saved.settle()
        XCTAssertFalse(saved.points(for: 3, duration: 300).isEmpty)
        try FileManager.default.removeItem(at: url)
        saved.observe(live, now: 7)
        await saved.settle()
        XCTAssertTrue(saved.points(for: 3, duration: 300).isEmpty)
    }
}
