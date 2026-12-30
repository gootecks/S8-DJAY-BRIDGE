@testable import DJRig
import S8Views
import XCTest

extension ProofBrowseTests {
    struct NoticeCase<Input> {
        let input: Input
        let reason: String
        let recovery: String?

        init(_ input: Input, _ reason: String, _ recovery: String?) {
            self.input = input
            self.reason = reason
            self.recovery = recovery
        }
    }

    private var restoreFeed: String {
        "Restore the djay feed off-air."
    }

    private var recoverUnknown: String {
        "Off-air, load and eject a test track on each empty deck."
    }

    private var previousRefusal: String {
        "Deck A: Previous load refused. No load was sent."
    }

    func testStaleBrowseRefusalTracksLiveBlockersWithoutRetryOrReselection() async throws {
        let workspace = try await readyWorkspace(.left, deck: 1)
        workspace.handle("S8_RIG browse left 1")
        var snapshot = browseReadout(stale: [4])
        workspace.browseReadout = { snapshot }
        var sends: [Int] = []
        let proof = ProofBrowse {
            sends.append($0)
            return true
        }
        var attempts = 0
        workspace.browseLoader = { request, readout, context in
            attempts += 1
            return await proof.load(request, readout: readout, context: context)
        }
        var logged: [String] = []
        workspace.browseRefusalLog = { logged.append($0.logLine) }
        let original = try XCTUnwrap(workspace.input(.left, decks: [:]).list)
        let selection = try XCTUnwrap(original.selection)
        XCTAssertEqual(original.rows[selection].id, "edit-37")
        await pressBrowse(workspace, on: .left)

        var output = RigPageOutput()
        var synchronized = 0
        workspace.browseSelection = { _, _ in synchronized += 1 }
        let staleReason = "Deck A blocked by Deck D: Live data missing."
        let cases = [
            NoticeCase(snapshot, staleReason, restoreFeed),
            NoticeCase(browseReadout(unknown: [4]), "Deck A: D state unknown.", recoverUnknown),
            NoticeCase(browseReadout(), previousRefusal, nil),
            NoticeCase(browseReadout(stale: [3]), "Deck A blocked by Deck C: Live data missing.", restoreFeed)
        ]
        for step in cases {
            snapshot = step.input
            try assertRecovery(step.reason, step.recovery, original: original, workspace: workspace, output: &output)
        }
        XCTAssertEqual(attempts, 1)
        XCTAssertTrue(sends.isEmpty)
        XCTAssertEqual(synchronized, 0)
        XCTAssertEqual(logged, ["Load refused: \(staleReason) \(restoreFeed)"])

        await pressBrowse(workspace, on: .left)
        XCTAssertEqual(attempts, 2)
        XCTAssertTrue(sends.isEmpty)
        XCTAssertEqual(workspace.protectedLoads[.left]?.refusedLoad?.reason, .peer(3, .stale))
    }

    private func assertRecovery(
        _ reason: String, _ recovery: String?, original: RigList, workspace: RigWorkspace, output: inout RigPageOutput
    ) throws {
        var submitted: RigPageInput?
        output.render(workspace, decks: [:]) { left, _ in submitted = left }
        let mirror = workspace.input(.left, decks: [:])
        let list = try XCTUnwrap(mirror.list)
        XCTAssertEqual(submitted, mirror, "Physical output must update even without new display snapshots")
        XCTAssertEqual(list.message, reason)
        XCTAssertEqual(list.recovery, recovery)
        XCTAssertEqual(list.rows, original.rows)
        XCTAssertEqual(list.selection, original.selection)
        XCTAssertEqual(mirror.page, .browser)
        XCTAssertNil(workspace.browseLoad)
    }

    func testRestartUnknownRefusalNamesRemainingDecksUntilProvenKnown() async throws {
        let workspace = try await readyWorkspace(.left, deck: 1)
        var snapshot = browseReadout(unknown: [2, 3, 4])
        workspace.browseReadout = { snapshot }
        workspace.browseLoader = { _, _, _ in
            XCTFail("Live recovery must not try to load")
            return .bridgeUnavailable
        }
        await pressBrowse(workspace, on: .left)

        let cases: [([Int], String)] = [
            ([2, 3, 4], "Deck A: B/C/D unknown since restart."),
            ([3, 4], "Deck A: C/D unknown since restart."),
            ([], previousRefusal)
        ]
        for (unknown, reason) in cases {
            snapshot = browseReadout(unknown: unknown)
            let list = try XCTUnwrap(workspace.input(.left, decks: [:]).list)
            XCTAssertEqual(list.message, reason)
            XCTAssertEqual(list.recovery, unknown.isEmpty ? nil : recoverUnknown)
            XCTAssertNil(workspace.browseLoad)
        }
    }

    private func browseReadout(stale: [Int] = [], unknown: [Int] = []) -> RigReadout {
        let source = RigSourceReading(sessionId: rigSession, state: .receiving, observationAgeMilliseconds: 0)
        let readings = Dictionary(uniqueKeysWithValues: (1 ... 4).map { deck in
            let reading = RigDeckReading(
                loadGeneration: 1,
                observationAgeMilliseconds: stale.contains(deck) ? RigFeedState.maxObservationAge : 0,
                hasLoadedTrack: false, observedPlaying: nil, loadUnknown: unknown.contains(deck)
            )
            return (deck, reading)
        })
        return RigReadout(health: "Live", decks: [:], source: source, deckReadings: readings)
    }
}
