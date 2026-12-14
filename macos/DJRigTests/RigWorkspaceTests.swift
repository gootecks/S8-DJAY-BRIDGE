@testable import DJRig
@testable import S8Views
import XCTest

@MainActor
final class RigWorkspaceTests: XCTestCase {
    private func makeDefaults() -> UserDefaults {
        let name = "RigWorkspaceTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        guard let defaults = UserDefaults(suiteName: name) else { preconditionFailure("No test domain") }
        return defaults
    }

    private func makeWorkspace(native: Bool = false) -> RigWorkspace {
        let workspace = RigWorkspace(defaults: makeDefaults())
        workspace.native = native
        return workspace
    }

    func testEventsParseOnlyExactLines() {
        XCTAssertEqual(RigWorkspaceEvent("S8_RIG deck left 3"), .deck(side: .left, deck: 3))
        XCTAssertEqual(RigWorkspaceEvent("S8_RIG browse right -1"), .browse(side: .right, delta: -1))
        XCTAssertEqual(RigWorkspaceEvent("S8_RIG press left down"), .press(side: .left, down: true))
        XCTAssertEqual(RigWorkspaceEvent("S8_RIG press right up"), .press(side: .right, down: false))
        XCTAssertEqual(
            RigWorkspaceEvent("S8_CONTROL display_button left 5 down"), .button(side: .left, slot: 5, down: true)
        )
        XCTAssertEqual(
            RigWorkspaceEvent("S8_CONTROL screen_encoder right 1 -4"), .encoder(side: .right, encoder: 1, delta: -4)
        )
        for line in [
            "", "S8_RIG deck left 2", "S8_RIG deck right 1", "S8_RIG deck middle 1", "S8_RIG browse left x",
            "S8_RIG press left sideways", "S8_RIG browse left", "S8_CONTROL display_button left 1 down",
            "S8_CONTROL display_button left 4 down", "S8_CONTROL screen_encoder left 5 1",
            "2026-12-12 INFO S8_RIG deck left 3"
        ] {
            XCTAssertNil(RigWorkspaceEvent(line), line)
        }
    }

    func testFollowsPhysicalSelectionPerSideUntilPinned() {
        let workspace = makeWorkspace()
        workspace.handle("S8_RIG deck left 3")
        XCTAssertEqual(workspace.deck(.left), 3)
        XCTAssertEqual(workspace.deck(.right), 2)

        workspace.select(1, on: .left)
        workspace.handle("S8_RIG deck left 3")
        workspace.handle("S8_RIG deck right 4")
        XCTAssertEqual(workspace.deck(.left), 1)
        XCTAssertEqual(workspace.deck(.right), 4)

        workspace.select(2, on: .left)
        XCTAssertEqual(workspace.deck(.left), 1, "A deck from the other side cannot be selected")
        workspace.unpinDeck(on: .left)
        XCTAssertEqual(workspace.deck(.left), 3)
    }

    func testDeckIsTheDefaultPageUntilChosenAndCoachStaysFirst() {
        let workspace = makeWorkspace()
        XCTAssertEqual(workspace.page(.left), .deck)
        XCTAssertEqual(workspace.page(.right), .deck)
        XCTAssertEqual(RigPage.allCases.first, .coach)
    }

    func testPagesAreRememberedPerDeckAndSurviveTheOtherSide() {
        let workspace = makeWorkspace()
        workspace.show(.coach, on: .left)
        workspace.show(.upNext, on: .right)
        workspace.handle("S8_RIG deck left 3")
        XCTAssertEqual(workspace.page(.left), .deck, "Deck C has not been given a page")
        workspace.show(.requests, on: .left)
        workspace.handle("S8_RIG deck left 1")
        XCTAssertEqual(workspace.page(.left), .coach)
        workspace.handle("S8_RIG deck left 3")
        XCTAssertEqual(workspace.page(.left), .requests)
        XCTAssertEqual(workspace.page(.right), .upNext)
    }

    func testPagePinKeepsPageAcrossDecksAndUnpinRemembersIt() {
        let workspace = makeWorkspace()
        workspace.show(.requests, on: .left)
        workspace.setPagePinned(true, on: .left)
        workspace.handle("S8_RIG deck left 3")
        XCTAssertEqual(workspace.page(.left), .requests)
        workspace.show(.coach, on: .left)
        XCTAssertEqual(workspace.pinnedPage(.left), .coach)
        workspace.setPagePinned(false, on: .left)
        XCTAssertEqual(workspace.page(.left), .coach)
        workspace.handle("S8_RIG deck left 1")
        XCTAssertEqual(workspace.page(.left), .requests, "Deck A kept the page chosen before the pin")
        XCTAssertEqual(workspace.page(.right), .deck)
    }

    func testLinkingIsOptInAndMirrorsPagesOnly() {
        let workspace = makeWorkspace()
        workspace.show(.coach, on: .left)
        XCTAssertEqual(workspace.page(.right), .deck)
        workspace.setLinked(true)
        workspace.show(.requests, on: .right)
        XCTAssertEqual(workspace.page(.left), .requests)
        XCTAssertEqual(workspace.deck(.left), 1)
        XCTAssertEqual(workspace.deck(.right), 2)
        workspace.setLinked(false)
        workspace.show(.upNext, on: .left)
        XCTAssertEqual(workspace.page(.right), .requests)
    }

    func testDisplayButtonsPageWithCoachFirstAndWrappingArrows() {
        let workspace = makeWorkspace()
        workspace.handle("S8_CONTROL display_button left 6 down")
        XCTAssertEqual(workspace.page(.left), .browser)
        workspace.handle("S8_CONTROL display_button left 6 up")
        workspace.handle("S8_CONTROL display_button left 2 down")
        XCTAssertEqual(workspace.page(.left), .coach)
        workspace.handle("S8_CONTROL display_button left 5 down")
        XCTAssertEqual(workspace.page(.left), RigPage.allCases.last)
        workspace.handle("S8_CONTROL display_button left 8 down")
        XCTAssertEqual(workspace.page(.left), .coach)
        workspace.handle("S8_CONTROL display_button right 7 down")
        XCTAssertEqual(workspace.page(.right), RigPage.allCases[3])
        XCTAssertEqual(workspace.page(.left), .coach)
        XCTAssertEqual(RigPage.allCases.first, .coach)
    }

    func testBrowseAndPressAreIgnoredUnlessNative() {
        let workspace = makeWorkspace(native: false)
        workspace.handle("S8_RIG browse left 1")
        workspace.handle("S8_RIG press left down")
        XCTAssertNil(workspace.overlayPage(.left))
        XCTAssertFalse(workspace.isPressed(.left))
        workspace.handle("S8_RIG deck left 3")
        XCTAssertEqual(workspace.deck(.left), 3)
    }

    func testNativeBrowseOverlaysOneSideAndPressRestoresIt() {
        let workspace = makeWorkspace(native: true)
        workspace.show(.deck, on: .left)
        workspace.handle("S8_RIG browse right -1")
        XCTAssertEqual(workspace.page(.right), .browser)
        XCTAssertEqual(workspace.basePage(.right), .deck)
        XCTAssertEqual(workspace.page(.left), .deck)

        workspace.handle("S8_RIG press right down")
        workspace.handle("S8_RIG press right down")
        XCTAssertTrue(workspace.isPressed(.right))
        XCTAssertEqual(workspace.page(.right), .deck)
        workspace.handle("S8_RIG press right up")
        XCTAssertFalse(workspace.isPressed(.right))
    }

    func testPinnedPageRefusesAutomaticBrowseOverlay() {
        let workspace = makeWorkspace(native: true)
        workspace.setPagePinned(true, on: .left)
        workspace.handle("S8_RIG browse left 1")
        XCTAssertEqual(workspace.page(.left), .deck)
        XCTAssertTrue(workspace.overlay(.browser, on: .left))
        XCTAssertEqual(workspace.page(.left), .browser)
    }

    func testDeckSwitchDuringOverlayAndHeldPressKeepsContext() {
        let workspace = makeWorkspace(native: true)
        workspace.show(.deck, on: .left)
        workspace.handle("S8_RIG browse left 1")
        workspace.handle("S8_RIG deck left 3")
        XCTAssertEqual(workspace.page(.left), .browser)
        workspace.handle("S8_RIG deck left 1")
        workspace.close(.left)
        XCTAssertEqual(workspace.page(.left), .deck)
    }

    func testExpandSavesBothContextsAndRestoreReturnsThem() {
        let workspace = makeWorkspace()
        workspace.show(.coach, on: .left)
        workspace.overlay(.requests, on: .right)
        workspace.expand(from: .left)
        XCTAssertTrue(workspace.expanded)
        XCTAssertEqual(workspace.page(.left), .browser)
        XCTAssertEqual(workspace.page(.right), .browser)

        workspace.close(.right)
        XCTAssertFalse(workspace.expanded)
        XCTAssertEqual(workspace.page(.left), .coach)
        XCTAssertEqual(workspace.page(.right), .requests)

        workspace.expand(from: .right)
        XCTAssertEqual(workspace.page(.left), .requests, "Expanding from a list keeps that list")
        workspace.show(.deck, on: .left)
        XCTAssertFalse(workspace.expanded)
        XCTAssertEqual(workspace.page(.right), .requests)
    }

    func testInputUsesDisplayedDeckAndHonestPartner() {
        let workspace = makeWorkspace()
        let loadedA = DeckSnapshot(deck: 1, title: "A track")
        let loadedC = DeckSnapshot(deck: 3, title: "C clip")
        let loadedB = DeckSnapshot(deck: 2, title: "B track")
        let decks = [1: loadedA, 3: loadedC, 2: loadedB, 4: DeckSnapshot(deck: 4)]

        var deckPage = workspace.input(.left, decks: decks)
        XCTAssertEqual(deckPage.page, .deck)
        XCTAssertEqual(deckPage.deck, loadedA)
        XCTAssertEqual(deckPage.partner, loadedC)
        XCTAssertNil(deckPage.list)
        XCTAssertNil(workspace.input(.right, decks: decks).partner, "An empty partner is omitted")

        workspace.show(.coach, on: .left)
        workspace.setPagePinned(true, on: .left)
        workspace.select(3, on: .left)
        deckPage = workspace.input(.left, decks: decks)
        XCTAssertEqual(deckPage.deck, loadedA, "Coach keeps the A/B mix pair despite a pin to C")
        XCTAssertEqual(deckPage.partner, loadedB)
        workspace.setCoachPair(left: 3, right: 2)
        XCTAssertEqual(workspace.input(.left, decks: decks).deck, loadedC)
        workspace.setCoachPair(left: 2, right: 2)
        XCTAssertEqual(workspace.coachDeck(.left), 3, "A pair needs one deck from each side")

        let missing = workspace.input(.left, decks: [:])
        XCTAssertEqual(missing.deck.deck, 3)
        XCTAssertEqual(missing.deck.notice, "No live deck data")
    }

    func testCoachKeepsTimingOnlyPartnerButDoesNotTreatV2PhaseAsMixEvidence() throws {
        let workspace = makeWorkspace()
        workspace.show(.coach, on: .left)
        var feed = RigFeedState(phase: .open)
        let frames = [
            rigSource(1, at: 5000),
            rigDeck(2, at: 5005, deck: 1, with: ["phase": 0.25]),
            rigDeck(3, at: 5010, deck: 2, with: ["phase": 0.25, "title": NSNull(), "artist": NSNull()]),
            rigDeck(4, at: 6010, deck: 1, with: ["phase": 0.25])
        ]
        for frame in frames {
            let data = try JSONSerialization.data(withJSONObject: frame)
            let now = try XCTUnwrap(frame["published_monotonic_ms"] as? Double)
            try feed.receive(HubFrame.makeDecoder().decode(HubFrame.self, from: data), at: now)
            let pair = workspace.input(.left, decks: feed.snapshot(at: now).decks)
            if now == 5010 {
                XCTAssertEqual(pair.partner?.elapsed, 7)
                XCTAssertEqual(
                    RigPageContent.evidence(pair.deck, pair.partner),
                    ["Pair evidence needs BPM or Camelot keys on both decks"]
                )
            } else if now == 6010 {
                XCTAssertEqual(pair.partner?.notice, "Deck telemetry stale")
                XCTAssertEqual(
                    RigPageContent.evidence(pair.deck, pair.partner),
                    ["Pair evidence needs track data on both decks"]
                )
            }
        }
    }

    func testPinnedDecksPersistButUnpinnedStayUnpinned() {
        let defaults = makeDefaults()
        let first = RigWorkspace(defaults: defaults)
        XCTAssertNil(first.pinnedDeck(.left))
        XCTAssertNil(first.pinnedDeck(.right))
        first.select(3, on: .left)
        first.select(4, on: .right)
        first.unpinDeck(on: .right)
        let second = RigWorkspace(defaults: defaults)
        XCTAssertEqual(second.pinnedDeck(.left), 3)
        XCTAssertNil(second.pinnedDeck(.right))
        XCTAssertEqual(second.deck(.right), 2)
    }

    func testFollowingNeedsARealSelectorReport() {
        let workspace = makeWorkspace(native: false)
        XCTAssertFalse(workspace.isFollowing(.left), "No selector report is not a followed selector")
        workspace.handle("S8_RIG deck left 1")
        XCTAssertTrue(workspace.isFollowing(.left))
        workspace.select(1, on: .left)
        XCTAssertFalse(workspace.isFollowing(.left))
        workspace.unpinDeck(on: .left)
        XCTAssertTrue(workspace.isFollowing(.left))
        workspace.native = true
        XCTAssertFalse(workspace.isFollowing(.left), "A mode change drops old reports")
    }
}

extension RigWorkspaceTests {
    func testLinkedPagesLoadBothCatalogsAndReleaseBrowserFocus() async {
        let left = RigBrowser(queues: RigQueues(), linked: nil, loader: { .empty })
        let right = RigBrowser(queues: RigQueues(), linked: nil, loader: { .empty })
        let workspace = RigWorkspace(defaults: makeDefaults(), left: left, right: right)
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
            defaults: makeDefaults(),
            left: RigBrowser(queues: queues, linked: nil, loader: { .empty }),
            right: RigBrowser(queues: queues, linked: nil, loader: { .empty })
        )
        workspace.native = true
        workspace.show(.upNext, on: .left)
        return workspace
    }

    private func selection(_ workspace: RigWorkspace) -> Int? {
        let list = workspace.browser(.left).list(for: .upNext)
        guard let index = list.selection else { return nil }
        return Int(list.rows[index].title.dropFirst())
    }

    func testBrowseAndEncoderCountEveryDetentAndReverseAtOnce() {
        let workspace = queuedWorkspace(items: 50)
        workspace.handle("S8_RIG browse left 5")
        XCTAssertEqual(selection(workspace), 5)
        workspace.handle("S8_RIG browse left -2")
        XCTAssertEqual(selection(workspace), 3)
        workspace.handle("S8_CONTROL screen_encoder left 1 4")
        XCTAssertEqual(selection(workspace), 7)
        workspace.handle("S8_CONTROL screen_encoder left 1 -7")
        XCTAssertEqual(selection(workspace), 0)
        workspace.handle("S8_CONTROL screen_encoder left 2 4")
        XCTAssertEqual(selection(workspace), 0, "Only encoder 1 scrolls")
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

    func testNativeAndLayoutPreferencesPersist() {
        let defaults = makeDefaults()
        let first = RigWorkspace(defaults: defaults)
        XCTAssertFalse(first.native)
        first.native = true
        var layout = RigPageLayout.standard
        layout.accent = "336699"
        first.pageLayout = layout
        let second = RigWorkspace(defaults: defaults)
        XCTAssertTrue(second.native)
        XCTAssertEqual(second.pageLayout, layout)
    }

    func testSideOverridesRenderPerSideAndRoundTrip() {
        let defaults = makeDefaults()
        let workspace = RigWorkspace(defaults: defaults)
        var right = RigPageLayout.standard
        right.accent = "FFB832"
        workspace.layoutDocument = RigLayoutDocument(name: "Split", layout: .standard, surfaces: ["right": right])
        let decks: [Int: DeckSnapshot] = [:]
        XCTAssertEqual(workspace.input(.left, decks: decks).layout, .standard)
        XCTAssertEqual(workspace.input(.right, decks: decks).layout, right)
        let restored = RigWorkspace(defaults: defaults)
        XCTAssertEqual(restored.layoutDocument, workspace.layoutDocument)
        XCTAssertEqual(restored.input(.right, decks: decks).layout, right)
    }

    func testSettingPageLayoutReplacesWholeDocument() {
        let workspace = RigWorkspace(defaults: makeDefaults())
        var right = RigPageLayout.standard
        right.accent = "FFB832"
        workspace.layoutDocument = RigLayoutDocument(name: "Split", layout: .standard, surfaces: ["right": right])
        var promoted = RigPageLayout.standard
        promoted.accent = "20D0C0"
        workspace.pageLayout = promoted
        XCTAssertEqual(workspace.layoutDocument.surfaces, [:])
        XCTAssertEqual(workspace.input(.right, decks: [:]).layout, promoted)
    }

    func testLegacyBaseLayoutIsReadAndInvalidDocumentIgnored() throws {
        let defaults = makeDefaults()
        var legacy = RigPageLayout.standard
        legacy.accent = "336699"
        try defaults.set(JSONEncoder().encode(legacy), forKey: RigWorkspace.layoutKey)
        XCTAssertEqual(RigWorkspace(defaults: defaults).pageLayout, legacy)
        defaults.set(Data("{\"schema\":\"bad\"}".utf8), forKey: RigWorkspace.documentKey)
        XCTAssertEqual(RigWorkspace(defaults: defaults).pageLayout, legacy)
    }
}
