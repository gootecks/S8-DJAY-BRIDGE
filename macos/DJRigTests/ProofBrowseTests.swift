@testable import DJRig
import Foundation
import S8Views
import XCTest

@MainActor
final class ProofBrowseTests: XCTestCase {
    func testEachSideLoadsTheDisplayedEditOnceAndLeavesOtherPageUntouched() async throws {
        for (side, deck) in [(PanelSide.left, 1), (.right, 2), (.left, 3), (.right, 4)] {
            let workspace = try await readyWorkspace(side, deck: deck)
            var requests: [RigProtectedLoad.Request] = []
            workspace.browseLoader = { request, _, current in
                guard current() else { return .changed }
                requests.append(request)
                return nil
            }
            let other = side.workspaceOpposite
            let otherPanel = workspace.input(other, decks: [:])
            workspace.handle("S8_RIG browse \(side.workspaceName) 1")
            let list = try XCTUnwrap(workspace.input(side, decks: [:]).list)
            XCTAssertEqual(list.rows[list.selection ?? 0].id, "edit-37")
            workspace.submitLoadContext(workspace.input(side, decks: [:]), on: side)
            workspace.handle("S8_RIG press \(side.workspaceName) down")
            workspace.handle("S8_RIG press \(side.workspaceName) down")
            workspace.handle("S8_RIG press \(side.workspaceName) up")
            await workspace.browseLoad?.value
            XCTAssertEqual(requests.map(\.selection.deck), [deck])
            XCTAssertEqual(requests.map(\.recordingID), ["edit-37"])
            XCTAssertEqual(requests.map(\.url.lastPathComponent), ["edit-37.wav"])
            XCTAssertEqual(workspace.page(side), .deck)
            XCTAssertEqual(workspace.input(other, decks: [:]), otherPanel)
        }
    }

    func testPausedBrowseSwitchesIdenticalPlaylistRowsWithoutKeepingTheOldSource() async throws {
        let workspace = try await readyWorkspace(.right, deck: 4)
        let browser = workspace.right
        let decks = Dictionary(uniqueKeysWithValues: (1 ... 4).map {
            ($0, DeckSnapshot(deck: $0, title: "", playing: false))
        })
        var output = RigPageOutput()
        var frames = 0
        browser.select(.playlist("same-name"))
        XCTAssertEqual(browser.source, .playlist("same-name"))
        output.render(workspace, decks: decks) { _, _ in frames += 1 }
        let first = workspace.input(.right, decks: decks)
        browser.select(.playlist("announcements"))
        XCTAssertEqual(browser.source, .playlist("announcements"))
        XCTAssertEqual(workspace.input(.right, decks: decks), first)
        output.render(workspace, decks: decks) { _, _ in frames += 1 }
        XCTAssertEqual(frames, 1)
        workspace.handle("S8_RIG press right down")
        XCTAssertEqual(workspace.protectedLoads[.right]?.refusedLoad?.reason, .sourceUnverified)
        workspace.handle("S8_RIG press right up")
    }

    func testOnlyDesignatedAnnouncementCrateCanStageItsExactRowOnSecondaryDeck() async throws {
        for (side, deck) in [(PanelSide.left, 3), (.right, 4)] {
            let workspace = try await readyWorkspace(side, deck: deck)
            let browser = workspace.browser(side)
            browser.select(.playlist("announcements"))
            var requests: [RigProtectedLoad.Request] = []
            workspace.browseLoader = { request, _, current in
                guard current() else { return .changed }
                requests.append(request)
                return nil
            }
            await pressBrowse(workspace, on: side)
            XCTAssertTrue(requests.isEmpty)
            let message = workspace.input(side, decks: [:]).list?.message
            XCTAssertTrue(message?.contains("Switch to BROWSE → Library.") == true)

            browser.toggleAnnouncementCrate()
            browser.select(.playlist("same-name"))
            await pressBrowse(workspace, on: side)
            XCTAssertTrue(requests.isEmpty)

            browser.select(.playlist("announcements"))
            workspace.physical(deck - 2, on: side)
            workspace.show(.browser, on: side)
            await pressBrowse(workspace, on: side)
            XCTAssertTrue(requests.isEmpty)
            let programDeckMessage = workspace.input(side, decks: [:]).list?.message
            XCTAssertTrue(programDeckMessage?.contains("Switch to BROWSE → Library.") == true)

            workspace.physical(deck, on: side)
            workspace.show(.browser, on: side)
            workspace.handle("S8_RIG browse \(side.workspaceName) 1")
            let otherPanel = workspace.input(side.workspaceOpposite, decks: [:])
            await pressBrowse(workspace, on: side)
            let request = try XCTUnwrap(requests.first)
            XCTAssertEqual(requests.count, 1)
            XCTAssertEqual(request.selection.deck, deck)
            XCTAssertEqual(request.selection.occurrence, "p:edit-37")
            XCTAssertEqual(request.recordingID, "edit-37")
            XCTAssertEqual(request.url.lastPathComponent, "edit-37.wav")
            XCTAssertEqual(workspace.page(side), .deck)
            XCTAssertEqual(workspace.input(side.workspaceOpposite, decks: [:]), otherPanel)
        }
    }

    private func stagedClip(_ side: PanelSide, deck: Int, nextUp: RigNextUp? = nil) async throws -> RigWorkspace {
        let workspace = try await readyWorkspace(side, deck: deck, nextUp: nextUp)
        let browser = workspace.browser(side)
        browser.select(.playlist("announcements"))
        browser.toggleAnnouncementCrate()
        workspace.browseLoader = { request, _, current in
            XCTAssertEqual(request.recordingID, "edit-23")
            XCTAssertEqual(request.selection.deck, deck)
            return current() ? nil : .changed
        }
        await pressBrowse(workspace, on: side)
        XCTAssertEqual(workspace.page(side), .deck)
        return workspace
    }

    func testBrowseNamesBlockingPeerAndGivesOffAirRecovery() async throws {
        let workspace = try await readyWorkspace(.right, deck: 2)
        let cases: [(RigProtectedLoad.Refusal, String)] = [
            (.peer(4, .stale), "Deck D: Live data missing. Restore the djay feed off-air."),
            (.peer(3, .playUnobserved), "Deck C: Play state unknown. Eject and reload off-air."),
            (.peer(4, .emptyPlaying), "Deck D: Play status conflicts. Check the deck in djay off-air."),
            (.peer(4, .identityUnknown), "Deck D: Track unknown. Reload it off-air."),
            (.peer(3, .positionUnknown), "Deck C: Track position unknown. Restore the djay feed off-air."),
            (.peer(3, .changed), "Deck C: Load or playback changed. Wait for the deck to settle.")
        ]
        var logged: [String] = []
        workspace.browseRefusalLog = { logged.append($0.logLine) }
        for (refusal, reason) in cases {
            workspace.browseLoader = { _, _, _ in refusal }
            await pressBrowse(workspace, on: .right)
            let expected = "Deck B blocked by \(reason)"
            XCTAssertEqual(workspace.input(.right, decks: [:]).list?.message, expected)
            XCTAssertEqual(logged.popLast(), "Load refused: \(expected)")
            XCTAssertTrue(logged.isEmpty)
        }
    }

    func testSecondCratePressRefusesStoppedAndUnknownVoiceDecks() async throws {
        let loaded = try XCTUnwrap(replayHiddenDecks("hidden").last)
        let unknown = try XCTUnwrap(replayHiddenDecks("restart").last)
        for (side, deck) in [(PanelSide.left, 3), (.right, 4)] {
            XCTAssertEqual(loaded.freshReading(deck)?.observedPlaying, false)
            XCTAssertEqual(loaded.freshReading(deck)?.hasLoadedTrack, true)
            XCTAssertEqual(unknown.freshReading(deck)?.loadUnknown, true)
            let cases = [(loaded, RigProtectedLoad.Refusal.occupied), (unknown, .restartUnknown("A/B/C/D"))]
            for (snapshot, reason) in cases {
                let workspace = try await stagedClip(side, deck: deck)
                workspace.browseReadout = { snapshot }
                workspace.browseLoader = { _, _, _ in
                    XCTFail("A second press must not reach the loader")
                    return nil
                }
                workspace.show(.browser, on: side)
                workspace.handle("S8_RIG browse \(side.workspaceName) 1")
                await pressBrowse(workspace, on: side)
                XCTAssertEqual(workspace.page(side), .browser)
                XCTAssertEqual(workspace.protectedLoads[side]?.refusedLoad?.reason, reason)
                if case .restartUnknown = reason {
                    let message = try XCTUnwrap(workspace.input(side, decks: [:]).list?.message)
                    XCTAssertTrue(message.contains("A/B/C/D unknown since restart"))
                    XCTAssertTrue(message.contains("load and eject a test track on each empty deck"))
                }
            }
        }
    }

    func testVoiceOnlyPlaybackKeepsTheFreshMusicReference() async throws {
        for (side, deck) in [(PanelSide.left, 3), (.right, 4)] {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let nextUp = RigNextUp(url: url)
            let workspace = try await stagedClip(side, deck: deck, nextUp: nextUp)
            workspace.show(.nextUp, on: side.workspaceOpposite)
            let music = deck - 2
            func observe(voiceOnly: Bool, clip: String = "edit-23", generation: UInt64 = 2) {
                func reading(_ id: String, playing: Bool, load: UInt64) -> RigDeckReading {
                    RigDeckReading(loadGeneration: load, observationAgeMilliseconds: 0, hasLoadedTrack: true,
                                   observedPlaying: playing, trackID: id)
                }
                let source = RigSourceReading(sessionId: rigSession, state: .receiving, observationAgeMilliseconds: 0)
                workspace.observe(RigReadout(health: "Live", decks: [:], source: source, deckReadings: [
                    1: reading("song-a", playing: music == 1 && !voiceOnly, load: generation),
                    2: reading("song-b", playing: music == 2 && !voiceOnly, load: generation),
                    deck: reading(clip, playing: voiceOnly, load: clip == "edit-23" ? 2 : 3)
                ]))
            }
            observe(voiceOnly: false)
            let reference = try XCTUnwrap(nextUp.presentation(loaded: []).reference)
            XCTAssertEqual(reference.deck, music)
            observe(voiceOnly: true)
            XCTAssertEqual(nextUp.presentation(loaded: []).reference, reference)
            observe(voiceOnly: true, generation: 3)
            XCTAssertNil(nextUp.presentation(loaded: []).reference, "Do not retain a replaced music load")
            observe(voiceOnly: true, clip: "other-music", generation: 3)
            XCTAssertEqual(nextUp.presentation(loaded: []).reference?.deck, deck)
            await nextUp.settle()
        }
    }
}

extension ProofBrowseTests {
    func testRevokingAndRestoringAnnouncementCrateDoesNotRearmAnInFlightPress() async throws {
        let workspace = try await readyWorkspace(.right, deck: 4)
        let browser = workspace.browser(.right)
        browser.select(.playlist("announcements"))
        browser.toggleAnnouncementCrate()
        workspace.browseLoader = { _, _, current in
            XCTAssertTrue(current())
            browser.toggleAnnouncementCrate()
            browser.toggleAnnouncementCrate()
            workspace.submitLoadContext(workspace.input(.right, decks: [:]), on: .right)
            return current() ? nil : .changed
        }
        await pressBrowse(workspace, on: .right)
        XCTAssertEqual(workspace.page(.right), .browser)
        let message = workspace.input(.right, decks: [:]).list?.message
        XCTAssertEqual(message, "Deck D: List or deck changed. Turn Browse to reselect the track.")
    }

    private func pressBrowse(_ workspace: RigWorkspace, on side: PanelSide) async {
        workspace.submitLoadContext(workspace.input(side, decks: [:]), on: side)
        workspace.handle("S8_RIG press \(side.workspaceName) down")
        workspace.handle("S8_RIG press \(side.workspaceName) up")
        await workspace.browseLoad?.value
    }

    private typealias Refusal = RigProtectedLoad.Refusal

    private var refusalMessages: [(Refusal, String)] {
        [
            (.changed, "Deck D: List or deck changed. Turn Browse to reselect the track."),
            (.noSelection, "Deck D: No track selected. Turn Browse to choose a track."),
            (.sourceUnverified, "Deck D: Browse-only list. Switch to BROWSE → Library."),
            (.sourceStale, "Deck D: Library is out of date. Choose Reload library."),
            (.identityUnverified, "Deck D: Can't verify this file. Choose a different local track."),
            (.targetUnverified, "Deck D isn't visible to DJ Rig. Show Four Decks in djay."),
            (.targetNotPinned, "Deck D isn't set for this panel. Pin an empty deck on this side."),
            (.targetNotEmpty, "Deck D isn't confirmed empty. Check the deck in djay before retrying."),
            (.libraryExpanded, "Deck D: djay's library is expanded and hides the decks. " +
                "Press Enter (or the collapse button) in djay, then load again."),
            (.panelExpanded, "Deck D: Close DJ Rig's expanded Browse panel before loading."),
            (.restartUnknown("B/C"), "Deck D: B/C unknown since restart. " +
                "Off-air, load and eject a test track on each empty deck."),
            (.selectionMismatch(expected: "Green", actual: "Blue"),
             "Deck D: djay has “Blue” selected. Click “Green” in djay."),
            (.selectionMismatch(expected: "Green", actual: nil),
             "Deck D: No selected djay track verified. Click “Green” in djay."),
            (.selectionAmbiguous("Green"), "Deck D: Multiple djay rows match “Green”. Choose a different local track."),
            (.bridgeUnavailable, "Deck D: Browse load unavailable. Start S8 with r9 and DJ Rig Browse."),
            (.deckStale, "Deck D: Live data missing. Restore the djay feed."),
            (.playing, "Deck D is playing. Pin an empty deck."),
            (.occupied, "Deck D already has a track. Eject it in djay or pin another deck."),
            (.focusChanged, "Deck D: Main library focus not verified. Click the track in djay's main list."),
            (.focusElsewhere(.search), "Deck D: djay Search has focus. Click the track in djay's main list."),
            (.focusElsewhere(.otherList), "Deck D: another djay list has focus. Click the track in djay's main list."),
            (.focusElsewhere(.otherWindow),
             "Deck D: the djay main window lost focus. Click the track in djay's main list."),
            (.focusElsewhere(.otherApp), "Deck D: djay is not in front. Click the track in djay's main list."),
            (.focusElsewhere(.otherControl),
             "Deck D: another djay control has focus. Click the track in djay's main list."),
            (.controlNotAllowed, "Deck D: Allow DJ Rig to control djay in Privacy & Security."),
            (.busy, "Deck D: Another load is in progress. Wait for it to finish."),
            (.timedOut, "Deck D: Load check timed out before sending. Press Browse again."),
            (.unconfirmed, "Deck D load unconfirmed. Check the deck in djay before pressing again.")
        ]
    }

    func testRefusalReportsDeckAndRecoveryOnceWithoutChangingTheRowsOrRetrying() async throws {
        let side = PanelSide.right
        for (refusal, expected) in refusalMessages {
            let workspace = try await readyWorkspace(side, deck: 4)
            var attempts = 0
            var logged: [String] = []
            workspace.browseRefusalLog = { logged.append($0.logLine) }
            workspace.browseLoader = { _, _, _ in
                attempts += 1
                return refusal
            }
            let shown = workspace.input(side, decks: [:])
            let original = try XCTUnwrap(shown.list)
            let other = workspace.input(.left, decks: [:])
            workspace.submitLoadContext(shown, on: side)
            workspace.handle("S8_RIG press right down")
            workspace.handle("S8_RIG press right down")
            workspace.handle("S8_RIG press right up")
            await workspace.browseLoad?.value
            workspace.submitLoadContext(workspace.input(side, decks: [:]), on: side)
            XCTAssertNil(workspace.browseLoad)
            XCTAssertEqual(attempts, 1)
            XCTAssertEqual(workspace.page(side), .browser)
            let after = try XCTUnwrap(workspace.input(side, decks: [:]).list)
            XCTAssertEqual(after.selection, original.selection)
            XCTAssertEqual(after.rows, original.rows)
            XCTAssertEqual(after.message, expected)
            let logMessage = switch refusal {
            case .selectionMismatch(_, nil): "Deck D: No selected djay track verified."
            case .selectionMismatch: "Deck D: Selected djay row does not match."
            case .selectionAmbiguous: "Deck D: Multiple djay rows match."
            default: expected
            }
            XCTAssertEqual(logged, ["\(refusal == .unconfirmed ? "Load unconfirmed" : "Load refused"): \(logMessage)"])
            XCTAssertEqual(workspace.input(.left, decks: [:]), other)
        }
    }

    func testTurningAwayAndBackWhileArmedRevokesTheAttempt() async throws {
        let workspace = try await readyWorkspace(.left, deck: 3)
        workspace.browseLoader = { _, _, current in
            workspace.handle("S8_RIG browse left 1")
            workspace.handle("S8_RIG browse left -1")
            workspace.submitLoadContext(workspace.input(.left, decks: [:]), on: .left)
            return current() ? nil : .changed
        }
        workspace.submitLoadContext(workspace.input(.left, decks: [:]), on: .left)
        workspace.handle("S8_RIG press left down")
        await workspace.browseLoad?.value
        XCTAssertEqual(workspace.page(.left), .browser)
        let message = workspace.input(.left, decks: [:]).list?.message
        XCTAssertEqual(message, "Deck C: List or deck changed. Turn Browse to reselect the track.")
    }

    func testRetargetedPanelStillNamesTheDeckWithAnUnconfirmedAttempt() async throws {
        let workspace = try await readyWorkspace(.left, deck: 3)
        workspace.browseLoader = { _, _, current in
            workspace.handle("S8_RIG deck left 1")
            workspace.show(.browser, on: .left)
            XCTAssertFalse(current())
            return .unconfirmed
        }
        workspace.submitLoadContext(workspace.input(.left, decks: [:]), on: .left)
        workspace.handle("S8_RIG press left down")
        await workspace.browseLoad?.value
        XCTAssertEqual(workspace.deck(.left), 1)
        XCTAssertEqual(workspace.page(.left), .browser)
        XCTAssertEqual(workspace.input(.left, decks: [:]).list?.message,
                       "Deck C load unconfirmed. Check the deck in djay before pressing again.")
    }

    func testSecondaryTargetNeedsFourDecksAndExactlyOneVisibleWaveform() {
        for deck in [3, 4] {
            XCTAssertTrue(ProofDjay.canTarget(deck, markedLayouts: ["Four Decks"], visibleWaveCount: 1))
            XCTAssertFalse(ProofDjay.canTarget(deck, markedLayouts: ["Two Decks"], visibleWaveCount: 1))
            XCTAssertFalse(ProofDjay.canTarget(deck, markedLayouts: ["Four Decks"], visibleWaveCount: 0))
            XCTAssertFalse(ProofDjay.canTarget(deck, markedLayouts: ["Four Decks"], visibleWaveCount: 2))
            XCTAssertFalse(ProofDjay.canTarget(deck, markedLayouts: ["Two Decks", "Four Decks"], visibleWaveCount: 1))
        }
        XCTAssertTrue(ProofDjay.canTarget(2, markedLayouts: ["Two Decks"], visibleWaveCount: 1))
        XCTAssertTrue(ProofDjay.canTarget(2, markedLayouts: ["Four Decks"], visibleWaveCount: 1))
    }

    func testFileWitnessDoesNotAcceptDifferentFileOrReplacedBytes() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = directory.appendingPathComponent("original.wav")
        let second = directory.appendingPathComponent("different edit.wav")
        try Data([1, 2, 3]).write(to: first)
        try FileManager.default.copyItem(at: first, to: second)
        let bound = try XCTUnwrap(ProofFileStamp(first))
        XCTAssertNotEqual(ProofFileStamp(second), bound)
        try Data([3, 2, 1]).write(to: first, options: .atomic)
        XCTAssertNotEqual(ProofFileStamp(first), bound)
    }

    private func readyWorkspace(_ side: PanelSide, deck: Int, nextUp: RigNextUp? = nil) async throws -> RigWorkspace {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        let tracks = try ["edit-23", "edit-37"].map { name in
            let url = directory.appendingPathComponent("\(name).wav")
            try Data(name.utf8).write(to: url)
            return BrowserTrack(id: name, title: "Same song", artist: "Artist",
                                duration: name == "edit-23" ? 23 : 37, localRecording: url)
        }
        let crates = ["announcements", "same-name"].map { id in
            BrowserPlaylist(id: id, name: "Voice", entries: RigCatalog.entries(tracks, prefix: "p:"), missing: 0)
        }
        let catalog = RigCatalog(tracks: RigCatalog.entries(tracks), playlists: crates, history: [], historyMissing: 0)
        let browser = RigBrowser(queues: RigQueues(), linked: nil, loader: { catalog })
        let workspace = RigWorkspace(defaults: makeWorkspaceDefaults(for: self),
                                     left: side == .left ? browser : nil, right: side == .right ? browser : nil,
                                     nextUp: nextUp)
        workspace.browseRoute = side == .left ? .left : .right
        workspace.handle("S8_RIG deck \(side.workspaceName) \(deck)")
        workspace.show(.browser, on: side)
        workspace.show(.coach, on: side.workspaceOpposite)
        await browser.settle()
        let source = RigSourceReading(sessionId: rigSession, state: .receiving, observationAgeMilliseconds: 0)
        let empty = RigDeckReading(loadGeneration: 1, observationAgeMilliseconds: 0, hasLoadedTrack: false,
                                   observedPlaying: nil)
        workspace.browseReadout = {
            RigReadout(health: "Live", decks: [:], source: source, deckReadings: [deck: empty])
        }
        return workspace
    }
}
