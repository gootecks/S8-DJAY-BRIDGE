@testable import DJRig
@testable import S8Views
import XCTest

extension RigWorkspaceTests {
    func testLinkedPagesLoadBothCatalogsAndReleaseBrowserFocus() async {
        let left = RigBrowser(queues: RigQueues(), linked: nil, loader: { .empty })
        let right = RigBrowser(queues: RigQueues(), linked: nil, loader: { .empty })
        let workspace = RigWorkspace(defaults: makeWorkspaceDefaults(for: self), left: left, right: right)
        XCTAssertEqual(left.loadState, .idle)
        XCTAssertEqual(right.loadState, .idle)
        workspace.setLinked(true)
        workspace.show(.browser, on: .right)
        await left.settle()
        await right.settle()
        XCTAssertEqual(left.loadState, .ready)
        XCTAssertEqual(right.loadState, .ready)
        workspace.show(.deck, on: .left)
        XCTAssertEqual(left.focusPage, .deck)
        XCTAssertEqual(right.focusPage, .deck)
    }

    private func queuedWorkspace(items: Int) -> RigWorkspace {
        let queues = RigQueues()
        for index in 0 ..< items {
            queues.add(trackID: nil, title: "T\(index)", subtitle: "", to: .upNext)
        }
        let workspace = RigWorkspace(
            defaults: makeWorkspaceDefaults(for: self),
            left: RigBrowser(queues: queues, linked: nil, loader: { .empty }),
            right: RigBrowser(queues: queues, linked: nil, loader: { .empty })
        )
        workspace.browseRoute = .left
        workspace.show(.upNext, on: .left)
        return workspace
    }

    private func selection(_ workspace: RigWorkspace) -> Int? {
        let list = workspace.browser(.left).list(for: .upNext)
        guard let index = list.selection else { return nil }
        return Int(list.rows[index].title.dropFirst())
    }

    func testOnlyDefaultEncoderOneMovesRowsAndBrowseReversesAtOnce() {
        let workspace = queuedWorkspace(items: 50)
        let controls = RigControls()
        controls.attach(workspace: workspace)
        controls.handle("S8_RIG browse left 5")
        XCTAssertEqual(selection(workspace), 5)
        controls.handle("S8_RIG browse left -2")
        XCTAssertEqual(selection(workspace), 3)
        controls.handle("S8_CONTROL screen_encoder left 1 50")
        XCTAssertEqual(selection(workspace), 4)
        controls.handle("S8_CONTROL screen_encoder left 1 -100")
        XCTAssertEqual(selection(workspace), 2)
        controls.handle("S8_CONTROL screen_encoder left 2 50")
        XCTAssertEqual(selection(workspace), 2, "Only encoder 1 scrolls by default")
    }

    func testBrowseDeltaIsBoundedAndStopsAtListEdges() {
        let workspace = queuedWorkspace(items: 50)
        workspace.handle("S8_RIG browse left 1000")
        XCTAssertEqual(selection(workspace), RigWorkspace.maxDetentsPerEvent)
        workspace.handle("S8_RIG browse left -9223372036854775807")
        XCTAssertEqual(selection(workspace), 0)
        workspace.handle("S8_RIG browse left -1")
        XCTAssertEqual(selection(workspace), 0, "Stops at the top")
        let short = queuedWorkspace(items: 3)
        short.handle("S8_RIG browse left 9")
        XCTAssertEqual(selection(short), 2, "Stops at the bottom")
        short.handle("S8_RIG browse left 0")
        XCTAssertEqual(selection(short), 2)
    }

    func testUnchangedBrowseFrameRefreshesLoadRevisionWithoutRedrawing() async {
        let workspace = await protectedBrowser()
        var output = RigPageOutput()
        var frames = 0
        output.render(workspace, decks: [:]) { _, _ in frames += 1 }

        workspace.right.objectWillChange.send()
        output.render(workspace, decks: [:]) { _, _ in frames += 1 }
        XCTAssertEqual(frames, 1)
        workspace.handle("S8_RIG press right down")
        XCTAssertEqual(workspace.protectedLoads[.right]?.refusedLoad?.reason, .deckStale)
        workspace.handle("S8_RIG press right up")

        workspace.right.move(1, on: .browser)
        workspace.handle("S8_RIG press right down")
        XCTAssertEqual(workspace.protectedLoads[.right]?.refusedLoad?.reason, .changed)
    }

    func testProtectedBrowseRevalidatesSelectionAndIgnoresRepeatedDownUntilRelease() async {
        let workspace = await protectedBrowser()
        workspace.submitLoadContext(workspace.input(.right, decks: [:]), on: .right)

        // Return to the same selected occurrence without publishing a new frame.
        workspace.right.move(1, on: .browser)
        workspace.right.move(-1, on: .browser)
        workspace.handle("S8_RIG press right down")
        XCTAssertEqual(
            workspace.input(.right, decks: [:]).list?.message,
            "Deck B: List or deck changed. Turn Browse to reselect the track."
        )

        workspace.right.move(1, on: .browser)
        workspace.submitLoadContext(workspace.input(.right, decks: [:]), on: .right)
        workspace.handle("S8_RIG press right down")
        workspace.handle("S8_RIG press right up")
        XCTAssertEqual(workspace.input(.right, decks: [:]).list?.message, "Browse only")

        workspace.handle("S8_RIG press right down")
        let refused = workspace.input(.right, decks: [:]).list
        XCTAssertEqual(refused?.message, "Deck B: Live data missing.")
        XCTAssertEqual(refused?.recovery, "Restore the djay feed off-air.")
    }

    func testProtectedBrowseDoesNotTakeAnOldTargetOrFallBackToDeckB() async {
        let workspace = await protectedBrowser()
        workspace.submitLoadContext(workspace.input(.right, decks: [:]), on: .right)
        workspace.handle("S8_RIG deck right 4")
        workspace.show(.browser, on: .right)
        workspace.handle("S8_RIG press right down")
        XCTAssertEqual(
            workspace.input(.right, decks: [:]).list?.message,
            "Deck D: List or deck changed. Turn Browse to reselect the track."
        )
        workspace.handle("S8_RIG press right up")

        workspace.submitLoadContext(workspace.input(.right, decks: [:]), on: .right)
        workspace.handle("S8_RIG press right down")
        let refused = workspace.input(.right, decks: [:]).list
        XCTAssertEqual(refused?.message, "Deck D: Live data missing.")
        XCTAssertEqual(refused?.recovery, "Restore the djay feed off-air.")
        XCTAssertEqual(workspace.deck(.right), 4)
    }

    private struct ProtectedTargetCase {
        let loaded: Bool
        let playing: Bool?
        var unknown = false
        var age: Double = 0
        let reason: String
        var recovery: String?
        var loggedReason: String?
    }

    func testProtectedBrowseRefusesPlayingOccupiedAndUnknownTargetsInPlace() async {
        let workspace = await protectedBrowser()
        workspace.handle("S8_RIG deck right 4")
        workspace.show(.browser, on: .right)
        let source = RigSourceReading(sessionId: "test", state: .receiving, observationAgeMilliseconds: 0)
        let cases = [
            ProtectedTargetCase(loaded: true, playing: true, reason: "Deck D is playing. Pin an empty deck."),
            ProtectedTargetCase(
                loaded: true, playing: false,
                reason: "Deck D already has a track. Eject it in djay or pin another deck."
            ),
            ProtectedTargetCase(
                loaded: false, playing: nil, unknown: true,
                reason: "Deck D: D unknown since restart.",
                recovery: "Off-air, load and eject a test track on each empty deck."
            ),
            ProtectedTargetCase(
                loaded: false, playing: nil, age: RigFeedState.maxObservationAge,
                reason: "Deck D: Live data missing.", recovery: "Restore the djay feed off-air.",
                loggedReason: "Deck D: Live data missing. Restore the djay feed."
            )
        ]
        var logged: [String] = []
        workspace.browseRefusalLog = { logged.append($0.logLine) }
        for target in cases {
            let reading = RigDeckReading(
                loadGeneration: 1, observationAgeMilliseconds: target.age, hasLoadedTrack: target.loaded,
                observedPlaying: target.playing, loadUnknown: target.unknown
            )
            workspace.browseReadout = {
                RigReadout(health: "Live", decks: [:], source: source, deckReadings: [4: reading])
            }
            workspace.submitLoadContext(workspace.input(.right, decks: [:]), on: .right)
            for _ in 0 ..< 2 {
                workspace.handle("S8_RIG press right down")
                XCTAssertEqual(workspace.page(.right), .browser)
                let list = workspace.input(.right, decks: [:]).list
                XCTAssertEqual(list?.message, target.reason)
                XCTAssertEqual(list?.recovery, target.recovery)
                workspace.handle("S8_RIG press right up")
            }
            let fullReason = target.recovery.map { "\(target.reason) \($0)" } ?? target.reason
            XCTAssertEqual(logged, Array(repeating: "Load refused: \(target.loggedReason ?? fullReason)", count: 2))
            logged.removeAll()
        }
    }

    func testProtectedBrowseRefusesAVisibleStaleCacheAndAnUnsupportedQueueOccurrence() async {
        let browser = await protectedBrowser()
        let reload = browser.right.reload()
        browser.submitLoadContext(browser.input(.right, decks: [:]), on: .right)
        browser.handle("S8_RIG press right down")
        XCTAssertEqual(
            browser.input(.right, decks: [:]).list?.message, "Deck B: Library is out of date. Choose Reload library."
        )
        await reload.value

        let queue = queuedWorkspace(items: 2)
        queue.submitLoadContext(queue.input(.left, decks: [:]), on: .left)
        queue.handle("S8_RIG press left down")
        XCTAssertEqual(
            queue.input(.left, decks: [:]).list?.message, "Deck A: Browse-only list. Switch to BROWSE → Library."
        )
        XCTAssertEqual(queue.page(.left), .upNext)
    }

    private func protectedBrowser() async -> RigWorkspace {
        let tracks = ["edit-23", "edit-37"].map {
            BrowserTrack(id: $0, title: "Same song", artist: "Fixture", genre: "", bpm: nil, key: nil)
        }
        let catalog = RigCatalog(tracks: RigCatalog.entries(tracks), playlists: [], history: [], historyMissing: 0)
        let browser = RigBrowser(queues: RigQueues(), linked: nil, loader: { catalog })
        let workspace = RigWorkspace(defaults: makeWorkspaceDefaults(for: self), right: browser)
        workspace.browseRoute = .right
        workspace.handle("S8_RIG deck right 2")
        workspace.show(.browser, on: .right)
        await browser.settle()
        return workspace
    }
}
