@testable import DJRig
@testable import S8Views
import XCTest

@MainActor
final class RigWorkspaceRulesTests: XCTestCase {
    private func workspaceWithRules() -> RigWorkspace {
        let workspace = RigWorkspace(
            defaults: makeWorkspaceDefaults(for: self),
            left: RigBrowser(queues: RigQueues(), linked: nil, loader: { .empty }),
            right: RigBrowser(queues: RigQueues(), linked: nil, loader: { .empty })
        )
        workspace.layoutDocument.pageRules = [
            "left": RigPageRule(idle: .coach, playing: .browser),
            "right": RigPageRule(idle: .upNext, playing: .coach)
        ]
        return workspace
    }

    private func reading(
        _ playing: Bool?, age: Double = 0, loaded: Bool = true, loadUnknown: Bool = false
    ) -> RigDeckReading {
        RigDeckReading(loadGeneration: 1, observationAgeMilliseconds: age, hasLoadedTrack: loaded,
                       observedPlaying: playing, loadUnknown: loadUnknown)
    }

    private func readout(
        _ readings: [Int: RigDeckReading], health: String = "Live", elapsed: Double = 4
    ) -> RigReadout {
        let decks = Dictionary(uniqueKeysWithValues: readings.map { deck, reading in
            (deck, DeckSnapshot(deck: deck, title: "Track \(deck)", elapsed: elapsed, duration: 120,
                                playing: reading.observedPlaying ?? true,
                                playbackInferred: reading.observedPlaying == nil))
        })
        return RigReadout(
            health: health, decks: decks,
            source: RigSourceReading(sessionId: "test", state: .receiving, observationAgeMilliseconds: 0),
            deckReadings: readings
        )
    }

    func testConditionalPagesFollowObservedTransportIndependently() {
        let workspace = workspaceWithRules()
        workspace.setLinked(true)
        workspace.physical(3, on: .left)
        workspace.physical(4, on: .right)
        workspace.observe(readout([3: reading(false), 4: reading(true)]))
        XCTAssertEqual(workspace.page(.left), .coach)
        XCTAssertEqual(workspace.page(.right), .coach)

        workspace.observe(readout([3: reading(true), 4: reading(false)]))
        XCTAssertEqual(workspace.page(.left), .browser)
        XCTAssertEqual(workspace.page(.right), .upNext)
        XCTAssertEqual(workspace.browser(.left).focusPage, .browser)
        XCTAssertEqual(workspace.browser(.right).focusPage, .upNext)
    }

    func testRulesIgnoreStaleUnloadedInferredAndUnknownEvidence() {
        let workspace = workspaceWithRules()
        workspace.observe(readout([1: reading(true), 2: reading(false)]))
        XCTAssertEqual(workspace.page(.left), .browser)
        XCTAssertEqual(workspace.page(.right), .upNext)

        workspace.observe(readout([1: reading(true, age: RigFeedState.maxObservationAge), 2: reading(nil)]))
        XCTAssertEqual(workspace.page(.left), .deck)
        XCTAssertEqual(workspace.page(.right), .deck)
        workspace.observe(readout([1: reading(false, loaded: false), 2: reading(false, loadUnknown: true)]))
        XCTAssertEqual(workspace.page(.left), .deck)
        XCTAssertEqual(workspace.page(.right), .deck)
        workspace.observe(readout([1: reading(true), 2: reading(true)], health: "Offline"))
        XCTAssertEqual(workspace.page(.left), .deck)
        XCTAssertEqual(workspace.page(.right), .deck)
    }

    func testPinAndManualPageOutrankRulesUntilAutomaticIsChosen() {
        let workspace = workspaceWithRules()
        workspace.observe(readout([1: reading(false), 3: reading(true)]))
        workspace.select(3, on: .left)
        workspace.physical(1, on: .left)
        XCTAssertEqual(workspace.page(.left), .browser, "Rules read the pinned deck, not the physical selector")
        workspace.setPagePinned(true, on: .left)
        workspace.observe(readout([3: reading(false)]))
        workspace.useAutomaticPage(on: .left)
        XCTAssertEqual(workspace.page(.left), .browser, "Automatic cannot clear a page pin")
        workspace.setPagePinned(false, on: .left)
        workspace.show(.deck, on: .left)
        workspace.overlay(.requests, on: .left)
        workspace.observe(readout([3: reading(true)]))
        XCTAssertEqual(workspace.basePage(.left), .deck, "An explicit Deck choice also suppresses rules")
        workspace.useAutomaticPage(on: .left)
        XCTAssertEqual(workspace.page(.left), .requests)
        workspace.close(.left)
        XCTAssertEqual(workspace.page(.left), .browser)
    }

    func testExpansionRestoresOverlayAndLatestAutomaticPageWithoutClearingHold() {
        let workspace = workspaceWithRules()
        workspace.overlay(.requests, on: .right)
        workspace.browseRoute = .left
        workspace.handle("S8_RIG press left down")
        workspace.observe(readout([1: reading(false), 2: reading(false)]))
        workspace.expand(from: .right)
        workspace.observe(readout([1: reading(true), 2: reading(true)]))
        XCTAssertEqual(workspace.page(.left), .requests)
        XCTAssertEqual(workspace.page(.right), .requests)
        XCTAssertTrue(workspace.isPressed(.left))

        workspace.close(.right)
        XCTAssertEqual(workspace.page(.left), .browser)
        XCTAssertEqual(workspace.page(.right), .requests)
        workspace.handle("S8_RIG press left up")
        XCTAssertFalse(workspace.isPressed(.left))
        workspace.close(.right)
        XCTAssertEqual(workspace.page(.right), .coach)
    }
}

extension RigWorkspaceRulesTests {
    private func workspaceWithCrate() -> RigWorkspace {
        let tracks = (1 ... 12).map { track("\($0)", "Track \($0)") }
        let crate = PlaylistSpec(id: "crate", name: "Crate", tracks: Array(tracks.reversed()), missing: 0)
        let library = catalog(tracks, playlists: [crate])
        return RigWorkspace(
            defaults: makeWorkspaceDefaults(for: self),
            left: RigBrowser(queues: RigQueues(), linked: nil, loader: { library }, window: 3),
            right: RigBrowser(queues: RigQueues(), linked: nil, loader: { library }, window: 3)
        )
    }

    private func pinnedBrowseWorkspace() -> RigWorkspace {
        let workspace = workspaceWithCrate()
        workspace.setCoachPair(left: 3, right: 2)
        workspace.show(.coach, on: .left)
        workspace.handle("S8_RIG deck left 3")
        workspace.show(.deck, on: .left)
        workspace.handle("S8_RIG deck left 1")
        workspace.handle("S8_RIG deck right 4")
        workspace.select(4, on: .right)
        workspace.show(.deck, on: .right)
        workspace.setPagePinned(true, on: .right)
        workspace.overlay(.browser, on: .right)
        workspace.browseRoute = .right
        return workspace
    }

    func testBrowseExpansionRestoresListAndPinsWithoutFreezingOppositeCoach() async {
        let workspace = pinnedBrowseWorkspace()
        let right = workspace.right
        await right.settle()

        let initial = readout([1: reading(false), 2: reading(false), 3: reading(true), 4: reading(false)])
        workspace.observe(initial)
        right.select(.playlist("crate"))
        workspace.handle("S8_RIG browse right 6")
        workspace.handle("S8_RIG browse right -1")
        let before = workspace.input(.right, decks: initial.decks)
        XCTAssertEqual(before.deck.deck, 4)
        XCTAssertEqual(before.list?.rows.map(\.id), ["p:8", "p:7", "p:6"])
        XCTAssertEqual(before.list?.selection, 1)
        let coach = workspace.input(.left, decks: initial.decks)
        XCTAssertEqual(coach.page, .coach)
        XCTAssertEqual(coach.deck.deck, 3)
        XCTAssertTrue(coach.deck.playing)
        XCTAssertEqual(coach.partner?.deck, 2, "Coach does not follow the pinned browse target")

        workspace.expand(from: .right)
        XCTAssertEqual(workspace.page(.left), .browser)
        workspace.handle("S8_RIG browse right -5")
        XCTAssertNotEqual(workspace.input(.right, decks: initial.decks).list, before.list)
        right.select(.library)
        workspace.handle("S8_RIG browse right 8")
        workspace.handle("S8_RIG deck right 2")
        workspace.handle("S8_RIG deck left 3")
        let later = readout(initial.deckReadings, elapsed: 17)
        workspace.observe(later)
        workspace.close(.left)

        XCTAssertEqual(workspace.pinnedDeck(.right), 4)
        XCTAssertEqual(workspace.pinnedPage(.right), .deck)
        XCTAssertEqual(workspace.input(.right, decks: later.decks).list, before.list)
        let leftDeck = workspace.input(.left, decks: later.decks)
        XCTAssertEqual(leftDeck.page, .deck)
        XCTAssertEqual(leftDeck.deck, later.decks[3])
        XCTAssertEqual(leftDeck.partner, later.decks[1])

        workspace.handle("S8_RIG deck left 1")
        let restoredCoach = workspace.input(.left, decks: later.decks)
        XCTAssertEqual(restoredCoach.page, .coach)
        XCTAssertEqual(restoredCoach.deck.elapsed, 17, "Restoring Coach uses live playback, not a saved frame")
        XCTAssertTrue(restoredCoach.deck.playing)
        XCTAssertEqual(restoredCoach.partner, later.decks[2])

        workspace.close(.right)
        workspace.unpinDeck(on: .right)
        XCTAssertEqual(workspace.deck(.right), 2)
        workspace.handle("S8_RIG deck right 4")
        XCTAssertEqual(workspace.deck(.right), 4)
        workspace.overlay(.browser, on: .right)
        XCTAssertEqual(workspace.input(.right, decks: later.decks).list, before.list)
    }

    func testLeftBrowseOpensAloneAndKeepsRightCoachLiveDuringFocusSwap() async {
        let workspace = workspaceWithCrate()
        workspace.setCoachPair(left: 1, right: 4)
        workspace.handle("S8_RIG deck right 4")
        workspace.show(.coach, on: .right)
        workspace.setPagePinned(true, on: .right)
        workspace.browseRoute = .left
        await workspace.left.reload().value
        workspace.handle("S8_RIG browse left 1")
        workspace.handle("S8_RIG browse left 5")
        workspace.handle("S8_RIG browse left -1")
        workspace.handle("S8_RIG deck left 3")
        workspace.handle("S8_RIG deck right 2")

        let later = readout([1: reading(false), 2: reading(false), 3: reading(false), 4: reading(true)], elapsed: 23)
        workspace.observe(later)
        let browser = workspace.input(.left, decks: later.decks)
        XCTAssertEqual(browser.page, .browser)
        XCTAssertEqual(browser.deck.deck, 3)
        XCTAssertEqual(browser.list?.rows.map(\.id), ["5", "6", "7"])
        XCTAssertEqual(browser.list?.selection, 1)
        let coach = workspace.input(.right, decks: later.decks)
        XCTAssertEqual(workspace.deck(.right), 2)
        XCTAssertEqual(coach.page, .coach)
        XCTAssertEqual(coach.deck, later.decks[4])
        XCTAssertTrue(coach.deck.playing)
        XCTAssertEqual(coach.deck.elapsed, 23)
        XCTAssertEqual(workspace.right.loadState, .idle)

        workspace.close(.left)
        XCTAssertEqual(workspace.page(.left), .deck)
        XCTAssertEqual(workspace.input(.right, decks: later.decks).deck, coach.deck)
    }

    func testLinkedReadStaysOffWhenHiddenOrSuspendedEvenWhenSourceChanges() {
        let snapshot = LinkedSnapshot(source: "Library", rows: [LinkedRow(title: "Track", subtitle: "")], selected: 0)
        let source = LinkedLibraryTestSource(.snapshot(snapshot))
        let scheduler = LinkedLibraryTestScheduler()
        let linked = LinkedLibrary(source: source, scheduler: scheduler, pollInterval: nil)
        let left = RigBrowser(queues: RigQueues(), linked: linked, loader: { .empty })
        let workspace = RigWorkspace(
            defaults: makeWorkspaceDefaults(for: self), left: left,
            right: RigBrowser(queues: RigQueues(), linked: nil, loader: { .empty })
        )
        left.select(.linked)
        XCTAssertTrue(scheduler.queuedBackground.isEmpty, "The initial Deck page must not start hidden AX work")

        workspace.overlay(.browser, on: .left)
        scheduler.step()
        XCTAssertEqual(source.targets, [.sidebar])
        workspace.suspend()
        scheduler.step() // Tear down the observer.
        left.select(.library)
        left.select(.linked)
        left.follow(.mainList)
        XCTAssertTrue(scheduler.queuedBackground.isEmpty, "Changing linked sources cannot undo suspension")
        XCTAssertFalse(left.canAddSelection)

        workspace.resume()
        scheduler.step()
        XCTAssertEqual(source.targets, [.sidebar, .mainList])
        XCTAssertTrue(left.canAddSelection)
        XCTAssertEqual(workspace.page(.right), .deck)
    }

    func testUnverifiedWaveformIgnoresZoomAndBrowseStillOwnsTheList() throws {
        let workspace = workspaceWithRules()
        var layout = RigPageLayout.standard
        layout.deckMode = .waveform
        workspace.pageLayout = layout
        workspace.physical(3, on: .left)
        workspace.physical(4, on: .right)
        let fresh = readout([3: reading(false), 4: reading(false)])
        workspace.observe(fresh)
        let deckC = try XCTUnwrap(workspace.input(.left, decks: fresh.decks).waveform)
        let deckD = try XCTUnwrap(workspace.input(.right, decks: fresh.decks).waveform)
        workspace.zoomWaveform(1, on: .left)
        XCTAssertEqual(workspace.input(.left, decks: fresh.decks).waveform, deckC)
        XCTAssertEqual(workspace.input(.right, decks: fresh.decks).waveform, deckD)

        workspace.browseRoute = .left
        workspace.handle("S8_RIG browse left 1")
        XCTAssertEqual(workspace.page(.left), .browser)
        XCTAssertNil(workspace.input(.left, decks: fresh.decks).waveform)
        workspace.zoomWaveform(-1, on: .left)
        workspace.close(.left)
        XCTAssertEqual(workspace.input(.left, decks: fresh.decks).waveform, deckC)
        XCTAssertNil(workspace.input(.left, decks: [3: DeckSnapshot(deck: 3, title: "Replacement")]).waveform)
        workspace.physical(1, on: .left)
        XCTAssertFalse(workspace.canZoomWaveform(on: .left))
        workspace.physical(3, on: .left)
        XCTAssertEqual(workspace.input(.left, decks: fresh.decks).waveform, deckC)
        let stale = readout([3: reading(false, age: RigFeedState.maxObservationAge), 4: reading(false)])
        workspace.observe(stale)
        XCTAssertNil(workspace.input(.left, decks: stale.decks).waveform)
        XCTAssertNotNil(workspace.input(.right, decks: stale.decks).waveform)
    }
}
