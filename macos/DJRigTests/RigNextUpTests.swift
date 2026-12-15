@testable import DJRig
@testable import S8Views
import XCTest

@MainActor
final class RigNextUpTests: XCTestCase {
    private let evidence = """
    {"track_id":"club","title":"Paper Comet (Night Remix)","artist":"Synthetic Artist B","source":"local",
     "availability":"available","played_after":2,"similarity":0.85,"key_step":-1,"intro_bars":16,"played":true}
    """
    private let partial = """
    {"track_id":"radio","title":"Paper Comet (Night Remix)","artist":"Synthetic Artist B","source":"soundcloud",
     "availability":"unknown","key_step":0}
    """
    private let unavailable = """
    {"track_id":"missing","title":"Paper Comet (Radio Edit)","source":"local","availability":"unavailable"}
    """

    func testMirroredWorkspaceBrowsesRankedEvidenceAndKeepsEachSelectionAcrossRefresh() async throws {
        let url = try sidecarURL()
        try write([reference("anchor", rows: [evidence, partial, unavailable])], to: url)
        let nextUp = RigNextUp(url: url, interval: 0)
        let workspace = makeWorkspace(nextUp)
        let live = readout([3: deck("anchor", playing: true), 4: deck("club")])
        workspace.physical(4, on: .right)
        workspace.show(.nextUp, on: .right)
        workspace.observe(live)
        await nextUp.settle()

        let input = workspace.input(.right, decks: live.decks)
        let list = try XCTUnwrap(input.list)
        XCTAssertEqual(input.deck.deck, 4)
        XCTAssertEqual(list.source, "Next Up · From Deck C")
        XCTAssertEqual(list.rows.map(\.id), ["club", "radio", "missing"])
        assertEvidence(list.rows)
        XCTAssertEqual(workspace.page(.left), .deck)
        XCTAssertEqual(workspace.right.loadState, .idle, "Next Up does not read the local library")
        XCTAssertFalse(workspace.right.addSelected(to: .nextUp))

        workspace.browse(1, on: .right)
        workspace.show(.nextUp, on: .left)
        await nextUp.settle()
        XCTAssertEqual(selected(workspace, .right), "radio")
        XCTAssertEqual(selected(workspace, .left), "club")
        try writePreview(workspace, readout: live)

        try write([reference("anchor", rows: [unavailable, partial, evidence])], to: url, revision: "second")
        workspace.observe(live)
        await nextUp.settle()
        XCTAssertEqual(selected(workspace, .right), "radio")
        XCTAssertEqual(selected(workspace, .left), "club")
        XCTAssertEqual(workspace.left.list(for: .nextUp).rows.map(\.id), ["missing", "radio", "club"])

        try write([reference("anchor", rows: [evidence, unavailable])], to: url, revision: "third")
        workspace.observe(live)
        await nextUp.settle()
        XCTAssertNil(selected(workspace, .right), "Do not silently highlight a different recording")
        XCTAssertEqual(selected(workspace, .left), "club")

        try write([reference("anchor", rows: [partial, evidence])], to: url, revision: "fourth")
        let staleLoadedDeck = deck("club", age: RigFeedState.maxObservationAge)
        workspace.observe(readout([3: deck("anchor", playing: true), 4: staleLoadedDeck]))
        await nextUp.settle()
        XCTAssertEqual(selected(workspace, .right), "radio")
        XCTAssertEqual(selected(workspace, .left), "club")
        XCTAssertFalse(workspace.right.list(for: .nextUp).rows[1].subtitle.contains("Loaded"))
    }

    func testReferenceMustBeUniqueFreshAndResolvedAndMayChangeAcrossDecks() async throws {
        let url = try sidecarURL()
        try write([reference("anchor", rows: [evidence]), reference("other", rows: [partial])], to: url)
        let nextUp = RigNextUp(url: url)
        let workspace = makeWorkspace(nextUp)
        workspace.show(.nextUp, on: .left)
        let original = readout([2: deck("anchor", playing: true)])
        workspace.observe(original)
        await nextUp.settle()
        XCTAssertEqual(selected(workspace, .left), "club")
        let invalid: [[Int: RigDeckReading]] = [
            [2: deck("anchor", playing: true), 4: deck("other", playing: true)],
            [2: deck("anchor", playing: true), 4: deck(nil, playing: true)],
            [2: deck(nil, playing: true)],
            [2: deck("anchor", playing: nil)],
            [2: deck("anchor", playing: true, age: RigFeedState.maxObservationAge)]
        ]
        for readings in invalid {
            workspace.observe(readout(readings))
            XCTAssertTrue(workspace.left.list(for: .nextUp).rows.isEmpty)
            XCTAssertNil(selected(workspace, .left))
        }

        let changed = readout([4: deck("other", playing: true)])
        workspace.observe(changed)
        XCTAssertNil(selected(workspace, .left), "Do not show the previous reference while a read is pending")
        await nextUp.settle()
        XCTAssertEqual(workspace.input(.left, decks: changed.decks).list?.source, "Next Up · From Deck D")
        XCTAssertEqual(selected(workspace, .left), "radio")
    }

    func testMissingAndAmbiguousFilesNeverReuseLastGoodRows() async throws {
        let url = try sidecarURL()
        let nextUp = RigNextUp(url: url, interval: 0)
        let workspace = makeWorkspace(nextUp)
        let live = readout([2: deck("anchor", playing: true)])
        workspace.show(.nextUp, on: .left)
        workspace.observe(live)
        await nextUp.settle()
        XCTAssertEqual(
            workspace.left.list(for: .nextUp).message, "Recommendations unavailable · no djaykit candidates"
        )

        try write([reference("anchor", rows: [evidence])], to: url)
        workspace.observe(live)
        await nextUp.settle()
        XCTAssertEqual(selected(workspace, .left), "club")

        for references in [
            [reference("anchor", rows: [evidence, evidence])],
            [reference("anchor", rows: [evidence]), reference("anchor", rows: [partial])],
            [reference("club", rows: [evidence]), reference("anchor", rows: [partial])],
            [reference("anchor", rows: (0 ... 50).map {
                #"{"track_id":"extra-\#($0)","title":"Extra","source":"local","availability":"unknown"}"#
            })]
        ] {
            try write(references, to: url)
            workspace.observe(live)
            await nextUp.settle()
            XCTAssertTrue(workspace.left.list(for: .nextUp).rows.isEmpty)
            XCTAssertEqual(workspace.left.list(for: .nextUp).message, "Invalid djaykit candidates")
        }
    }

    func testLateReadCannotPublishToANewerGenerationOfTheSameRecording() async throws {
        let url = try sidecarURL()
        try write([reference("anchor", rows: [evidence])], to: url)
        let stale = RigNextUpFile.read(url, unchangedSince: nil)
        try write([reference("anchor", rows: [partial])], to: url, revision: "replacement")
        let current = RigNextUpFile.read(url, unchangedSince: nil)
        let (replies, reply) = AsyncStream<RigNextUpFile.Read>.makeStream()
        defer { reply.finish() }
        let first = expectation(description: "old reference read requested")
        let second = expectation(description: "new reference read requested")
        let reads = NextUpReadSignals(first: first, second: second)
        let nextUp = RigNextUp { _ in
            await reads.requested()
            var iterator = replies.makeAsyncIterator()
            return await iterator.next() ?? .unavailable
        }
        let workspace = makeWorkspace(nextUp)
        workspace.show(.nextUp, on: .left)
        workspace.observe(readout([2: deck("anchor", playing: true)]))
        await fulfillment(of: [first], timeout: 1)
        workspace.observe(readout([2: deck("anchor", playing: true, generation: 2)]))
        reply.yield(stale)
        await fulfillment(of: [second], timeout: 1)
        XCTAssertTrue(workspace.left.list(for: .nextUp).rows.isEmpty)
        reply.yield(current)
        reply.finish()
        await nextUp.settle()
        XCTAssertEqual(selected(workspace, .left), "radio")
    }

    private func assertEvidence(_ rows: [RigListRow]) {
        XCTAssertEqual(rows.map(\.subtitle), [
            "local · Loaded · Played · After ×2 · Sound 85% · Key −1 · Intro 16 bars · Synthetic Artist B",
            "soundcloud · Availability unknown · Key same · Synthetic Artist B",
            "local · Unavailable"
        ], "Identical titles retain separate provenance; missing embedding and intro evidence stay omitted")
    }

    private func writePreview(_ workspace: RigWorkspace, readout: RigReadout) throws {
        guard let path = ProcessInfo.processInfo.environment["RIG_NEXT_UP_PNG_DIR"] else { return }
        let output = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let panels: [(String, PanelSide)] = [("left", .left), ("right", .right)]
        for (name, side) in panels {
            let bitmap = RigPageRenderer.render(workspace.input(side, decks: readout.decks))
            let frame = try XCTUnwrap(S8Frame.make(screen: side, bitmap: bitmap))
            let decoded = try XCTUnwrap(S8Frame.decodeLiteral(frame))
            XCTAssertTrue(decoded.writePNG(to: output.appendingPathComponent("next-up-\(name).png")))
        }
    }

    private func makeWorkspace(_ nextUp: RigNextUp) -> RigWorkspace {
        RigWorkspace(
            defaults: makeWorkspaceDefaults(for: self),
            left: RigBrowser(queues: RigQueues(), linked: nil, loader: { .empty }),
            right: RigBrowser(queues: RigQueues(), linked: nil, loader: { .empty }),
            waveforms: RigWaveforms(cache: nil), nextUp: nextUp
        )
    }

    private func selected(_ workspace: RigWorkspace, _ side: PanelSide) -> String? {
        let list = workspace.browser(side).list(for: .nextUp)
        return list.selection.map { list.rows[$0].id }
    }

    private func sidecarURL() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        return directory.appendingPathComponent("next-up.json")
    }

    private func reference(_ track: String, rows: [String]) -> String {
        """
        {"track_id":"\(track)","rows":[\(rows.joined(separator: ","))]}
        """
    }

    private func write(_ references: [String], to url: URL, revision: String = "first") throws {
        let json = """
        {"schema":"next-up/1","revision":"\(revision)","references":[\(references.joined(separator: ","))]}
        """
        try Data(json.utf8).write(to: url, options: .atomic)
    }

    private func deck(
        _ track: String?, playing: Bool? = false, age: Double = 0, generation: UInt64 = 1
    ) -> RigDeckReading {
        RigDeckReading(
            loadGeneration: generation, observationAgeMilliseconds: age, hasLoadedTrack: true,
            observedPlaying: playing, trackID: track
        )
    }

    private func readout(_ readings: [Int: RigDeckReading]) -> RigReadout {
        let decks = readings.map { deck, reading in
            (deck, DeckSnapshot(deck: deck, title: "Track", playing: reading.observedPlaying ?? false))
        }
        return RigReadout(
            health: "Live", decks: Dictionary(uniqueKeysWithValues: decks),
            source: RigSourceReading(sessionId: "test", state: .receiving, observationAgeMilliseconds: 0),
            deckReadings: readings
        )
    }
}

private actor NextUpReadSignals {
    private var calls = 0
    private let first: XCTestExpectation
    private let second: XCTestExpectation

    init(first: XCTestExpectation, second: XCTestExpectation) {
        self.first = first
        self.second = second
    }

    func requested() {
        calls += 1
        if calls == 1 {
            first.fulfill()
        } else if calls == 2 {
            second.fulfill()
        }
    }
}
