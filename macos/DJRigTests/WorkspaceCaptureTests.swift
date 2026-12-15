@testable import DJRig
import Foundation
@testable import S8Views
import XCTest

/// Uses local fixtures and the production record pipe, not djay, the real library or an S8.
@MainActor
final class WorkspaceCaptureTests: XCTestCase {
    private func makeWorkspace(tracks: [BrowserTrack] = [], linked: LinkedLibrary? = nil) throws -> RigWorkspace {
        let name = "WorkspaceCaptureTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        let catalog = RigCatalog(tracks: RigCatalog.entries(tracks), playlists: [], history: [], historyMissing: 0)
        let queues = RigQueues()
        return RigWorkspace(
            defaults: defaults, left: RigBrowser(queues: queues, linked: linked, loader: { catalog }),
            right: RigBrowser(queues: queues, linked: nil, loader: { catalog })
        )
    }

    private func sortedSearchWorkspace() throws -> RigWorkspace {
        let tracks = (0 ..< 10).map { index in
            BrowserTrack(
                id: "edit-\(index)", title: index == 9 ? "Decoy" : "Cafe Sessions",
                artist: "Edit \(index)", genre: "House", bpm: Double(100 + index), key: nil
            )
        }
        let workspace = try makeWorkspace(tracks: tracks)
        workspace.layoutDocument.pageRules["left"] = RigPageRule(idle: .deck, playing: .coach)
        workspace.select(4, on: .right)
        return workspace
    }

    private func openSortedSearch(_ workspace: RigWorkspace) async {
        XCTAssertTrue(workspace.overlay(.browser, on: .right))
        await workspace.right.settle()
        workspace.right.query = "cafe"
        workspace.right.sort = .bpm
        workspace.right.descending = true
        workspace.browse(7, on: .right)
        workspace.browse(-1, on: .right)
    }

    private func observe(_ workspace: RigWorkspace, decks: [Int: DeckSnapshot]) {
        workspace.observe(RigReadout(
            health: "Live", decks: decks,
            source: RigSourceReading(sessionId: "workspace-fixture", state: .receiving, observationAgeMilliseconds: 0),
            deckReadings: decks.mapValues {
                RigDeckReading(
                    loadGeneration: 1, observationAgeMilliseconds: 0, hasLoadedTrack: true, observedPlaying: $0.playing
                )
            }
        ))
    }

    func testCoachAndSortedSearchRestoreAfterExpansionUsingCurrentPlayback() async throws {
        let workspace = try sortedSearchWorkspace()
        let playing = DeckSnapshot(deck: 1, title: "Warm-up", bpm: "123", elapsed: 12, duration: 120, playing: true)
        var decks = [
            1: playing, 2: DeckSnapshot(deck: 2, title: "Next mix", bpm: "126"),
            4: DeckSnapshot(deck: 4, title: "Right target")
        ]
        observe(workspace, decks: decks)
        let before = try captureWorkspace(workspace, decks: decks)
        XCTAssertEqual(workspace.input(.left, decks: decks).page, .coach)
        XCTAssertEqual(workspace.input(.left, decks: decks).partner?.title, "Next mix")
        await openSortedSearch(workspace)
        let browser = workspace.input(.right, decks: decks)
        let savedList = try XCTUnwrap(browser.list)
        let params = workspace.right.params
        XCTAssertEqual(workspace.right.status, "Local · Library · 9 of 10 tracks")
        XCTAssertEqual(browser.deck.deck, 4)
        XCTAssertEqual(try selectedID(savedList), "edit-2")
        XCTAssertEqual(savedList.rows.map(\.id), ["edit-6", "edit-5", "edit-4", "edit-3", "edit-2", "edit-1"])
        let independent = try captureWorkspace(workspace, decks: decks)
        XCTAssertEqual(independent[.left]?.bytes, before[.left]?.bytes)
        XCTAssertNotEqual(independent[.right]?.bytes, before[.right]?.bytes)
        try export(independent, named: "coach-and-local-search")

        workspace.expand(from: .right)
        await workspace.left.settle()
        XCTAssertTrue(workspace.expanded)
        workspace.browse(4, on: .left)
        let expandedLeft = workspace.input(.left, decks: decks)
        XCTAssertEqual(expandedLeft.page, .browser)
        XCTAssertEqual(try selectedID(XCTUnwrap(expandedLeft.list)), "edit-4")
        XCTAssertEqual(workspace.input(.right, decks: decks).list, savedList)
        XCTAssertEqual(workspace.left.query, "")
        let expanded = try captureWorkspace(workspace, decks: decks)
        XCTAssertNotEqual(expanded[.left]?.bytes, independent[.left]?.bytes)
        try export(expanded, named: "expanded-local-search")

        decks[1] = DeckSnapshot(deck: 1, title: "Warm-up", bpm: "123", elapsed: 12, duration: 120)
        observe(workspace, decks: decks)
        workspace.close(.left)
        XCTAssertFalse(workspace.expanded)
        XCTAssertNil(workspace.overlayPage(.left))
        XCTAssertEqual(workspace.input(.left, decks: decks).page, .deck)
        XCTAssertEqual(workspace.overlayPage(.right), .browser)
        XCTAssertEqual(workspace.pinnedDeck(.right), 4)
        XCTAssertEqual(workspace.right.source, .library)
        XCTAssertEqual(workspace.right.params, params)
        XCTAssertEqual(workspace.input(.right, decks: decks).list, savedList, "restore selected ID and window anchor")
        let restored = try captureWorkspace(workspace, decks: decks)
        XCTAssertNotEqual(restored[.left]?.bytes, independent[.left]?.bytes)
        XCTAssertNotEqual(restored[.left]?.bytes, expanded[.left]?.bytes)
        XCTAssertEqual(restored[.right]?.bytes, independent[.right]?.bytes)
        try export(restored, named: "conditional-deck-restored")
    }

    func testDeckFooterAndThemeOnOneSideDoNotChangeItsPartnerPanel() throws {
        let workspace = try makeWorkspace()
        let decks = [
            1: DeckSnapshot(deck: 1, title: "Left partner", elapsed: 5, duration: 90),
            2: DeckSnapshot(deck: 2, title: "Right partner", elapsed: 14, duration: 90),
            3: DeckSnapshot(deck: 3, title: "Left clip", elapsed: 32, duration: 100),
            4: DeckSnapshot(deck: 4, title: "Right clip", elapsed: 42, duration: 100, playing: true)
        ]
        workspace.handle("S8_RIG deck left 3")
        workspace.handle("S8_RIG deck right 4")
        observe(workspace, decks: decks)
        let standard = try captureWorkspace(workspace, decks: decks)
        var layout = RigPageLayout.standard
        layout.footerModule = .status
        workspace.layoutDocument.surfaces["right"] = layout
        let status = try captureWorkspace(workspace, decks: decks)
        XCTAssertEqual(status[.left]?.bytes, standard[.left]?.bytes)
        XCTAssertNotEqual(status[.right]?.bytes, standard[.right]?.bytes, "status is not the partner deck footer")

        layout.accent = "FFB832"
        workspace.layoutDocument.surfaces["right"] = layout
        let left = workspace.input(.left, decks: decks)
        let right = workspace.input(.right, decks: decks)
        XCTAssertEqual(left.deck.title, "Left clip")
        XCTAssertEqual(left.layout.footerModule, .partner)
        XCTAssertEqual(right.deck.title, "Right clip")
        XCTAssertEqual(right.partner?.title, "Right partner")
        XCTAssertEqual(right.layout, layout)
        let themed = try capture((left, right))
        XCTAssertEqual(themed[.left]?.bytes, standard[.left]?.bytes)
        XCTAssertNotEqual(themed[.right]?.bytes, status[.right]?.bytes, "applying the accent must change panel pixels")
        try export(themed, named: "deck-and-status-theme")
    }

    func testWaveformUsesOnlyTimingOnDecksCAndD() throws {
        let workspace = try makeWorkspace()
        workspace.physical(3, on: .left)
        workspace.physical(4, on: .right)
        var decks = [
            3: DeckSnapshot(deck: 3, title: "Timing only", elapsed: 10, duration: 80, playing: true),
            4: DeckSnapshot(deck: 4, title: "Position unavailable", duration: 90)
        ]
        observe(workspace, decks: decks)
        let standard = try captureWorkspace(workspace, decks: decks)
        workspace.layoutDocument.layout.deckMode = .waveform
        let left = workspace.input(.left, decks: decks)
        let right = workspace.input(.right, decks: decks)
        XCTAssertEqual(left.deck.deck, 3)
        XCTAssertEqual(right.deck.deck, 4)
        XCTAssertEqual(left.layout.deckMode, .waveform)
        XCTAssertEqual(right.layout.deckMode, .waveform)
        XCTAssertTrue(try XCTUnwrap(left.waveform).render() == WaveformPanel.render(
            WaveformSnapshot(liveDeck: 3, state: .playing, time: 10, duration: 80), tiles: [], zoomSeconds: 8
        ), "C must render real progress, not analysis")
        XCTAssertTrue(try XCTUnwrap(right.waveform).render() == WaveformPanel.render(
            WaveformSnapshot(liveDeck: 4, state: .paused, duration: 90), tiles: [], zoomSeconds: 8
        ), "D has a duration but no verified position or peaks")
        let initial = try capture((left, right))
        XCTAssertNotEqual(initial[.left]?.bytes, standard[.left]?.bytes)
        XCTAssertNotEqual(initial[.right]?.bytes, standard[.right]?.bytes)
        try export(initial, named: "waveform-c-timing-d-unknown")

        decks[3] = DeckSnapshot(deck: 3, title: "Timing only", elapsed: 14, duration: 80, playing: true)
        observe(workspace, decks: decks)
        let advanced = try captureWorkspace(workspace, decks: decks)
        XCTAssertNotEqual(advanced[.left]?.bytes, initial[.left]?.bytes)
        XCTAssertEqual(advanced[.right]?.bytes, initial[.right]?.bytes)
        decks[4] = DeckSnapshot(deck: 4, title: "Position unavailable", elapsed: 25, duration: 90)
        observe(workspace, decks: decks)
        let bothTimed = try captureWorkspace(workspace, decks: decks)
        XCTAssertEqual(bothTimed[.left]?.bytes, advanced[.left]?.bytes)
        XCTAssertNotEqual(bothTimed[.right]?.bytes, advanced[.right]?.bytes)
        try export(bothTimed, named: "waveform-c-and-d-timing")
    }
}

extension WorkspaceCaptureTests {
    func testLargeLibraryTurnsAndRapidReversalReachThePipe() async throws {
        let tracks = (0 ..< 4096).map { index in
            BrowserTrack(
                id: "id-\(index)", title: String(format: "Recording %04d", index),
                artist: "Local", genre: "", bpm: nil, key: nil
            )
        }
        let workspace = try makeWorkspace(tracks: tracks)
        workspace.browseRoute = .right
        workspace.show(.browser, on: .right)
        await workspace.right.settle()
        XCTAssertEqual(workspace.right.resultCount, 4096)
        let decks = [1: DeckSnapshot(deck: 1, title: "Steady partner", elapsed: 8, duration: 120, playing: true)]
        workspace.observe(RigReadout(health: "Live", decks: decks))
        var previous = try captureWorkspace(workspace, decks: decks)
        var renderedAt: [UInt64] = []
        var durations: [UInt64] = []
        var cursor = 0
        for delta in [32, 32, 32, 1, -1, 1, -1, -32, -32, -32] {
            let start = DispatchTime.now().uptimeNanoseconds
            workspace.handle("S8_RIG browse right \(delta)")
            let left = workspace.input(.left, decks: decks)
            let right = workspace.input(.right, decks: decks)
            let frames = try capture((left, right))
            let finish = DispatchTime.now().uptimeNanoseconds
            durations.append(finish - start)
            renderedAt.append(finish)
            cursor += delta
            XCTAssertEqual(try selectedID(XCTUnwrap(right.list)), "id-\(cursor)")
            XCTAssertNotEqual(frames[.right]?.bytes, previous[.right]?.bytes)
            XCTAssertEqual(frames[.left]?.bytes, previous[.left]?.bytes)
            previous = frames
        }
        XCTAssertEqual(try selectedID(XCTUnwrap(workspace.input(.right, decks: decks).list)), "id-0")
        let worst = try XCTUnwrap(frameGaps(renderedAt).max())
        print("Turn-to-highlight via pair pipe (ns): \(statistics(durations)); worst highlight gap \(worst)")
    }

    func testSlowUnavailableAXDoesNotStopAdvancingPartnerFrames() async throws {
        let scheduler = HeldAXScheduler()
        let linked = LinkedLibrary(source: UnavailableAX(), scheduler: scheduler, pollInterval: nil)
        let workspace = try makeWorkspace(linked: linked)
        workspace.show(.browser, on: .left)
        await workspace.left.settle()
        workspace.left.select(.linked)
        XCTAssertEqual(scheduler.backgroundJobs.count, 1)
        var renderedAt: [UInt64] = []
        var previous: [PanelSide: CapturedRecord]?
        for elapsed in 8 ... 12 {
            // Delay the AX result across several frames, then deny permission; no sleep or live AX.
            if elapsed == 11 {
                try scheduler.finishRead()
            }
            let right = DeckSnapshot(deck: 2, title: "Advancing partner", elapsed: Double(elapsed),
                                     duration: 120, playing: true)
            let decks = [2: right]
            workspace.observe(RigReadout(health: "Live", decks: decks))
            let leftInput = workspace.input(.left, decks: decks)
            let rightInput = workspace.input(.right, decks: decks)
            let frames = try capture((leftInput, rightInput))
            renderedAt.append(DispatchTime.now().uptimeNanoseconds)
            XCTAssertEqual(rightInput.deck, right)
            let list = try XCTUnwrap(leftInput.list)
            XCTAssertTrue(list.rows.isEmpty)
            XCTAssertNil(list.selection)
            XCTAssertEqual(list.message, elapsed < 11 ? "Reading the djay sidebar…"
                : LinkedAvailability.noPermission.message(for: .sidebar))
            if let previous {
                XCTAssertNotEqual(frames[.right]?.bytes, previous[.right]?.bytes)
                if elapsed == 11 {
                    XCTAssertNotEqual(frames[.left]?.bytes, previous[.left]?.bytes)
                } else {
                    XCTAssertEqual(frames[.left]?.bytes, previous[.left]?.bytes)
                }
            }
            previous = frames
        }
        XCTAssertTrue(scheduler.backgroundJobs.isEmpty)
        try export(XCTUnwrap(previous), named: "unavailable-ax-and-playing-deck")
        let gaps = frameGaps(renderedAt)
        print("Advancing playback frame gaps via pair pipe (ns), AX pending then unavailable: \(statistics(gaps))")
    }

    private func selectedID(_ list: RigList) throws -> String {
        let index = try XCTUnwrap(list.selection)
        return try XCTUnwrap(list.rows.indices.contains(index) ? list.rows[index].id : nil)
    }

    private func export(_ records: [PanelSide: CapturedRecord], named name: String) throws {
        let path = ProcessInfo.processInfo.environment["RIG_WORKSPACE_CAPTURE"]?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !path.isEmpty else { return }
        let folder = URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for side in [PanelSide.left, .right] {
            let record = try XCTUnwrap(records[side])
            let url = folder.appendingPathComponent("\(name)-\(side.workspaceName).png")
            XCTAssertTrue(record.bitmap.writePNG(to: url), "Could not write \(url.path)")
        }
    }

    private func frameGaps(_ timestamps: [UInt64]) -> [UInt64] {
        zip(timestamps.dropFirst(), timestamps).map { later, earlier in later - earlier }
    }

    /// Nearest-rank percentiles: descriptive only, never pass/fail thresholds.
    private func statistics(_ samples: [UInt64]) -> String {
        let sorted = samples.sorted()
        return "p50 \(sorted[(sorted.count * 50 + 99) / 100 - 1]), "
            + "p95 \(sorted[(sorted.count * 95 + 99) / 100 - 1]), worst \(sorted[sorted.count - 1])"
    }
}

private final class UnavailableAX: LinkedSource {
    func read(_: LinkedTarget) -> LinkedReading {
        .unavailable(.noPermission)
    }

    func move(_: LinkedTarget, by _: Int) -> Bool {
        false
    }
}

/// The test owns both queues so a pending read lasts exactly as many samples as requested.
private final class HeldAXScheduler: LinkedScheduler, @unchecked Sendable {
    private(set) var backgroundJobs: [@Sendable () -> Void] = []
    private var mainJobs: [@MainActor @Sendable () -> Void] = []

    func background(_ job: @escaping @Sendable () -> Void) {
        backgroundJobs.append(job)
    }

    func main(_ job: @escaping @MainActor @Sendable () -> Void) {
        mainJobs.append(job)
    }

    @MainActor
    func finishRead() throws {
        XCTAssertEqual(backgroundJobs.count, 1)
        let background = try XCTUnwrap(backgroundJobs.first)
        backgroundJobs.removeFirst()
        background()
        XCTAssertEqual(mainJobs.count, 1)
        let main = try XCTUnwrap(mainJobs.first)
        mainJobs.removeFirst()
        main()
    }
}
