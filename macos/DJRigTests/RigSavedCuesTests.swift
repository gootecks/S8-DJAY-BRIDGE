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

    private nonisolated static func savedMarkers(color: String = "#F042B3") throws -> DjaySavedCues {
        let cuePoints: [[String: Any]] = [
            // The colourless cue 7 from #101. The other entries are synthetic, not a v6 section capture.
            ["time": 51.428, "endTime": -1.0, "number": 7, "comment": ""],
            ["time": 96.0, "number": 7, "comment": "Break"],
            ["time": 150.0, "number": 7, "color": "#F42"],
            ["time": 180.0, "number": 7, "color": color]
        ]
        let userData: [String: Any] = [
            "cuePoints": cuePoints,
            "sections": [["time": 120.0, "comment": "Chorus", "color": color]]
        ]
        let archive = try PropertyListSerialization.data(
            fromPropertyList: ["$objects": ["$null", userData] as [Any]], format: .binary, options: 0
        )
        let user = try KeyedArchive.decode(archive)
        return DjaySavedCues(duration: 300, points: DjayLibrarySnapshot.makeCuePoints(user))
    }

    private func cueReading(
        track: String? = "recording", generation: UInt64 = 1, session: String = rigSession,
        duration: Double = 300, deck: Int = 3
    ) -> RigReadout {
        let reading = RigDeckReading(
            loadGeneration: generation, observationAgeMilliseconds: 50, hasLoadedTrack: true,
            observedPlaying: false, trackID: track
        )
        return RigReadout(
            health: "Live",
            decks: [deck: DeckSnapshot(deck: deck, title: "Same title", elapsed: 80, duration: duration)],
            source: RigSourceReading(sessionId: session, state: .receiving, observationAgeMilliseconds: 20),
            deckReadings: [deck: reading]
        )
    }

    func testResolvedDeckDAcceptsSavedCueDriftButOmitsCuesPastLiveEnd() async throws {
        let libraryDuration = 219.45469665527344
        let liveDuration = 219.4035
        let endCue = DjayCuePoint(time: liveDuration, endTime: nil, name: "End", number: nil, storedColorHex: "#F042B3")
        let pastEndCue = DjayCuePoint(time: 219.44, endTime: nil, name: nil, number: nil, storedColorHex: nil)
        let saved = try RigSavedCues(url: cueDatabase()) { _, ids in
            guard ids.contains("recording") else { return [:] }
            return ["recording": DjaySavedCues(duration: libraryDuration, points: [endCue, pastEndCue])]
        }
        saved.observe(cueReading(duration: liveDuration, deck: 4), now: 0)
        await saved.settle()

        XCTAssertEqual(saved.points(for: 4, duration: liveDuration), [
            DeckSnapshot.Cue(time: liveDuration, name: "End", color: "#F042B3")
        ])
        XCTAssertEqual(saved.points(for: 4, duration: libraryDuration + 0.09).map(\.time), [liveDuration, 219.44])
        XCTAssertTrue(saved.points(for: 4, duration: libraryDuration - 0.101).isEmpty)
        XCTAssertTrue(saved.points(for: 4, duration: libraryDuration + 0.101).isEmpty)
    }

    func testShortClipKeepsRelativeDurationLimitAndRejectsInvalidLiveDurations() async throws {
        let point = DjayCuePoint(time: 1, endTime: nil, name: nil, number: nil, storedColorHex: nil)
        let saved = try RigSavedCues(url: cueDatabase()) { _, ids in
            guard ids.contains("recording") else { return [:] }
            return ["recording": DjaySavedCues(duration: 5, points: [point])]
        }
        saved.observe(cueReading(duration: 4.96), now: 0)
        await saved.settle()

        XCTAssertEqual(saved.points(for: 3, duration: 4.96).map(\.time), [1])
        // A 50 ms difference is greater than 1% of the shorter live duration.
        XCTAssertTrue(saved.points(for: 3, duration: 4.95).isEmpty)
        for duration: Double? in [nil, 0, -1, .nan, .infinity] {
            XCTAssertTrue(saved.points(for: 3, duration: duration).isEmpty)
        }
    }

    func testOnlyCurrentResolvedLoadGetsSavedColorsAndBothDeckViewsLoseThemOnRevocation() async throws {
        let saved = try RigSavedCues(url: cueDatabase()) { _, ids in
            try ids.contains("recording") ? ["recording": Self.savedMarkers()] : [:]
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
        XCTAssertEqual(cues.map(\.time), [51.428, 96, 150, 180])
        XCTAssertEqual(cues.map(\.color), [nil, nil, "#F42", "#F042B3"])
        XCTAssertEqual(cues.first { $0.time == 96 }?.name, "Break")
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
            let panel = try XCTUnwrap(visible[.left])
            let baseline = try XCTUnwrap(hidden[.left])
            assertCueFlags(panel.bitmap, comparedTo: baseline.bitmap, mode: mode)
            XCTAssertEqual(visible[.right]?.digest, hidden[.right]?.digest)
            if let path = ProcessInfo.processInfo.environment["RIG_WORKSPACE_CAPTURE"], !path.isEmpty {
                let folder = URL(fileURLWithPath: path, isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let file = folder.appendingPathComponent("saved-cues-\(mode.rawValue).png")
                XCTAssertTrue(panel.bitmap.writePNG(to: file))
            }
        }
    }

    private func assertCueFlags(_ marked: Bitmap, comparedTo revoked: Bitmap, mode: RigDeckMode) {
        // The flag heads are sampled in the fixed standard page, or in its fitted waveform overview.
        let main = RigPageLayout.standard.main
        let scale = mode == .standard ? 1 : main.height / CGFloat(Metrics.height)
        let width = (main.width - 16) * scale
        let left = main.midX - width / 2
        let top = mode == .standard ? main.minY + 52 : main.minY + 212 * scale
        let topRow = Int(top + scale)
        let centerRow = Int(top + 4.5 * scale)
        func column(_ seconds: Double) -> Int {
            Int(left + width * seconds / 300)
        }
        let empty = S8Frame.rgb565(Pixel(red: 8, green: 10, blue: 14))
        let override = S8Frame.rgb565(Pixel(red: 0xF0, green: 0x42, blue: 0xB3))
        for time in [51.428, 96, 150] {
            let cueColumn = column(time)
            XCTAssertEqual(S8Frame.rgb565(marked.pixel(column: cueColumn, row: centerRow)), empty, "\(mode): \(time)")
            let outline = marked.pixel(column: cueColumn, row: topRow)
            XCTAssertNotEqual(outline, revoked.pixel(column: cueColumn, row: topRow), "\(mode): no outline at \(time)")
        }
        XCTAssertEqual(S8Frame.rgb565(marked.pixel(column: column(180), row: centerRow)), override, "\(mode)")
        XCTAssertNotEqual(revoked.pixel(column: column(180), row: centerRow),
                          marked.pixel(column: column(180), row: centerRow), "\(mode): stale override")
        for row in topRow ... centerRow {
            XCTAssertEqual(marked.pixel(column: column(120), row: row), revoked.pixel(column: column(120), row: row),
                           "\(mode): separate section metadata is not a cue")
        }
    }

    func testCueRefreshTracksWALChangesAndDropsResultsAfterRestartOrLostLibrary() async throws {
        let url = try cueDatabase()
        let wal = URL(fileURLWithPath: url.path + "-wal")
        let saved = RigSavedCues(url: url) { _, _ in
            let changed = FileManager.default.fileExists(atPath: wal.path)
            return try ["recording": Self.savedMarkers(color: changed ? "#111111" : "#222222")]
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
