@testable import DJRig
import S8Views
import XCTest

@MainActor
final class RigProtectedLoadTests: XCTestCase {
    func testSameLabelDifferentOccurrenceCannotInheritSubmittedRevision() throws {
        var load = RigProtectedLoad()
        let edit23 = try selection(row: "edit-23")
        let edit37 = try selection(row: "edit-37")
        load.submit(edit23)
        XCTAssertNil(load.selectionRefusal(for: edit23))
        XCTAssertEqual(load.selectionRefusal(for: edit37), .changed)
        XCTAssertEqual(try load.selectionRefusal(for: selection(row: "edit-23", deck: 4)), .changed)
        XCTAssertEqual(try load.selectionRefusal(for: selection(row: "edit-23", source: .playlist("crate"))), .changed)
    }

    func testRestoringIdenticalSelectionCannotRestoreOldSubmission() throws {
        var load = RigProtectedLoad()
        let selected = try selection(row: "one")
        load.submit(selected)
        load.invalidate()
        XCTAssertEqual(load.selectionRefusal(for: selected), .changed)
        load.submit(selected)
        XCTAssertNil(load.selectionRefusal(for: selected))
        load.forgetSubmission()
        XCTAssertEqual(load.selectionRefusal(for: selected), .noSelection)
    }

    func testSameOccurrenceCannotInheritADifferentLocalRecording() throws {
        var load = RigProtectedLoad()
        let selected = try selection(row: "same-row")
        let first = BrowserTrack(id: "recording-1", title: "Song",
                                 localRecording: URL(fileURLWithPath: "/tmp/one.wav"))
        let moved = BrowserTrack(id: "recording-1", title: "Song",
                                 localRecording: URL(fileURLWithPath: "/tmp/two.wav"))
        let reused = BrowserTrack(id: "recording-2", title: "Song", localRecording: first.localRecording)
        load.submit(selected, track: first)
        XCTAssertEqual(load.selectionRefusal(for: selected, track: moved), .changed)
        XCTAssertEqual(load.selectionRefusal(for: selected, track: reused), .changed)
        XCTAssertEqual(load.selectionRefusal(for: selected), .changed)
    }

    func testSelectionRequiresUniqueArtistTitleAndDurationInBothLists() throws {
        let edit = BrowserTrack(id: "a", title: "Song", artist: "Band", duration: 23)
        let copy = BrowserTrack(id: "b", title: "Song", artist: "Band", duration: 23)
        let identity = try XCTUnwrap(ProofIdentity(edit))
        let row = SidebarSnapshot.Row(kind: .track, title: "Song", artist: "Band", time: "0:23", selected: true)
        let other = SidebarSnapshot.Row(kind: .track, title: "Song", artist: "Band", time: "0:37", selected: false)
        XCTAssertEqual(identity.index(in: [other, row]), 1)
        XCTAssertNil(identity.index(in: [row, row]))
        XCTAssertNil(identity.index(in: [other]))
        XCTAssertNil(identity.index(in: [.init(kind: .track, title: "Song", time: "0:23", selected: true)]))
        XCTAssertFalse(ProofIdentity.unique(edit, in: RigCatalog.entries([edit, copy])))
    }

    func testPanelPipeEncodesOneDatedLoadForTheRequestedDeck() throws {
        let pipe = Pipe()
        let writer = try PanelOutput(input: pipe.fileHandleForWriting) { XCTFail($0) }
        let reader = pipe.fileHandleForReading
        defer {
            writer.close()
            try? reader.close()
        }
        let delivered = expectation(description: "bridge header")
        let before = UInt64(Date().timeIntervalSince1970 * 1000)
        reader.readabilityHandler = { handle in
            handle.readabilityHandler = nil
            let data = handle.availableData
            XCTAssertEqual(data.count, 12)
            XCTAssertEqual(data.prefix(5), Data([0x53, 0x38, 0x4C, 0x44, 4]))
            let sent = data.dropFirst(5).reversed().reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            XCTAssertGreaterThanOrEqual(sent, before)
            XCTAssertLessThanOrEqual(sent, UInt64(Date().timeIntervalSince1970 * 1000))
            delivered.fulfill()
        }
        XCTAssertFalse(writer.sendLoad(5))
        XCTAssertTrue(writer.sendLoad(4))
        wait(for: [delivered], timeout: 2)
    }

    func testOneShotDispatchRejectsChangedContextWrongDeckAndTimeout() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("music".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let track = BrowserTrack(id: "edit", title: "Song", artist: "Band", duration: 23, localRecording: file)
        let request = try RigProtectedLoad.Request(selection: selection(row: "edit"), revision: 1,
                                                   track: track, url: file, fileStamp: XCTUnwrap(ProofFileStamp(file)))
        enum Scenario { case changed, wrongDeck, timeout, landed }
        for scenario in [Scenario.changed, .wrongDeck, .timeout, .landed] {
            var notes: [Int] = []
            let start = DispatchTime.now()
            var now = start
            var snapshot = evidence()
            let peers = try ProofPeers(deck: 2) { snapshot }
            let loader = ProofBrowse { deck in
                notes.append(deck)
                if scenario == .wrongDeck {
                    snapshot = self.evidence(landed: 1)
                }
                if scenario == .landed {
                    snapshot = self.evidence(landed: 2)
                }
                return true
            }
            do {
                try await loader.dispatch(request, peers: peers, context: { scenario != .changed },
                                          now: { now }, nextPoll: { now = start + .seconds(5) })
                XCTAssertEqual(scenario, .landed)
            } catch {
                XCTAssertNotEqual(scenario, .landed)
                XCTAssertEqual(error as? RigProtectedLoad.Refusal, scenario == .changed ? .changed : .unconfirmed)
            }
            XCTAssertEqual(notes, scenario == .changed ? [] : [2])
        }
    }

    private func evidence(landed: Int? = nil) -> RigReadout {
        var decks: [Int: DeckSnapshot] = [:]
        var readings: [Int: RigDeckReading] = [:]
        for deck in 1 ... 4 {
            let loaded = deck == landed
            readings[deck] = RigDeckReading(loadGeneration: loaded ? 2 : 1, observationAgeMilliseconds: 0,
                                            hasLoadedTrack: loaded, observedPlaying: loaded ? false : nil,
                                            trackID: loaded ? "edit" : nil)
            if loaded {
                decks[deck] = DeckSnapshot(deck: deck, title: "Song", elapsed: 0)
            }
        }
        let source = RigSourceReading(sessionId: rigSession, state: .receiving, observationAgeMilliseconds: 0)
        return RigReadout(health: "Live", decks: decks, source: source, deckReadings: readings)
    }

    private func selection(
        row: String, deck: Int = 2, source: BrowserSource = .library
    ) throws -> RigProtectedLoad.Selection {
        let list = RigList(source: "Local", rows: [RigListRow(id: row, title: "Same song", subtitle: "Artist")],
                           selection: 0, message: nil)
        return try XCTUnwrap(RigProtectedLoad.Selection(page: .browser, source: source, list: list, deck: deck))
    }
}
