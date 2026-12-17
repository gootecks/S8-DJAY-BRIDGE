@testable import DJRig
@testable import S8Views
import XCTest

@MainActor
final class RigBrowseRouteTests: XCTestCase {
    private func makeDefaults() -> UserDefaults {
        let name = "RigBrowseRouteTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        guard let defaults = UserDefaults(suiteName: name) else { preconditionFailure("No test domain") }
        return defaults
    }

    private func makeWorkspace(browseRoute: RigBrowseRoute = .none) -> RigWorkspace {
        let workspace = RigWorkspace(
            defaults: makeDefaults(),
            left: RigBrowser(queues: RigQueues(), linked: nil, loader: { .empty }),
            right: RigBrowser(queues: RigQueues(), linked: nil, loader: { .empty })
        )
        workspace.browseRoute = browseRoute
        return workspace
    }

    func testDefaultIgnoresBothBrowseKnobsButFollowsSelectors() {
        let workspace = makeWorkspace()
        for side in [PanelSide.left, .right] {
            workspace.handle("S8_RIG browse \(side.workspaceName) 1")
            workspace.handle("S8_RIG press \(side.workspaceName) down")
            XCTAssertNil(workspace.overlayPage(side))
            XCTAssertFalse(workspace.isPressed(side))
        }
        workspace.handle("S8_RIG deck left 3")
        workspace.handle("S8_RIG deck right 4")
        XCTAssertEqual(workspace.deck(.left), 3)
        XCTAssertEqual(workspace.deck(.right), 4)
    }

    func testOnlyOwnedBrowseKnobOpensAnOverlayAndReportsRefusal() {
        for (route, side) in [(RigBrowseRoute.left, PanelSide.left), (.right, .right)] {
            let workspace = makeWorkspace(browseRoute: route)
            let other = side.workspaceOpposite
            workspace.handle("S8_RIG browse \(other.workspaceName) 1")
            XCTAssertNil(workspace.overlayPage(other))
            workspace.overlay(.requests, on: other)
            workspace.handle("S8_RIG press \(other.workspaceName) down")
            XCTAssertEqual(workspace.page(other), .requests)
            XCTAssertFalse(workspace.isPressed(other))

            workspace.handle("S8_RIG browse \(side.workspaceName) -1")
            XCTAssertEqual(workspace.page(side), .browser)
            workspace.handle("S8_RIG press \(side.workspaceName) down")
            workspace.handle("S8_RIG press \(side.workspaceName) down")
            XCTAssertTrue(workspace.isPressed(side))
            XCTAssertEqual(workspace.page(side), .browser)
            XCTAssertTrue(workspace.input(side, decks: [:]).list?.message?.contains("No track selected") == true)
            workspace.handle("S8_RIG press \(side.workspaceName) up")
            XCTAssertFalse(workspace.isPressed(side))
            workspace.close(side)
            XCTAssertEqual(workspace.page(side), .deck)
        }
    }

    func testOwnedBrowsePressOnlyReturnsToDeckInLinkedMode() {
        for (route, side, linked) in [(RigBrowseRoute.left, PanelSide.left, false), (.right, .right, true)] {
            let workspace = makeWorkspace(browseRoute: route)
            let other = side.workspaceOpposite
            workspace.physical(side.workspaceDecks[1], on: side)
            workspace.show(.coach, on: side)
            workspace.physical(side.workspaceDecks[0], on: side)
            workspace.setLinked(linked)
            workspace.show(.browser, on: side)
            if !linked {
                workspace.show(.requests, on: other)
            }

            workspace.close(side)
            XCTAssertEqual(workspace.page(side), .browser, "Generic close is only for overlays and expansion")
            workspace.handle("S8_RIG press \(side.workspaceName) down")
            XCTAssertEqual(workspace.page(side), linked ? .deck : .browser)
            XCTAssertEqual(workspace.page(other), linked ? .browser : .requests)
            XCTAssertEqual(workspace.linked, linked)

            workspace.physical(side.workspaceDecks[1], on: side)
            XCTAssertEqual(workspace.page(side), .coach)
            workspace.handle("S8_RIG press \(side.workspaceName) up")
            workspace.handle("S8_RIG press \(side.workspaceName) down")
            XCTAssertEqual(workspace.page(side), .coach, "An unrelated page is not dismissed")
        }
    }

    func testIndependentExpandedListRefusesInPlaceAndExplicitCloseRestoresEachLayer() {
        let workspace = makeWorkspace(browseRoute: .left)
        workspace.show(.browser, on: .left)
        workspace.overlay(.coach, on: .left)
        workspace.overlay(.requests, on: .right)
        workspace.expand(from: .left)

        workspace.handle("S8_RIG press left down")
        XCTAssertTrue(workspace.expanded)
        XCTAssertTrue(workspace.input(.left, decks: [:]).list?.message?.contains("No track selected") == true)
        XCTAssertFalse(workspace.input(.right, decks: [:]).list?.message?.contains("No track selected") == true)

        workspace.close(.left)
        XCTAssertFalse(workspace.expanded)
        XCTAssertEqual(workspace.overlayPage(.left), .coach)
        XCTAssertEqual(workspace.overlayPage(.right), .requests)
        workspace.close(.left)
        XCTAssertEqual(workspace.page(.left), .browser)
        XCTAssertFalse(workspace.input(.left, decks: [:]).list?.message?.contains("No track selected") == true)
    }

    func testOwnedBrowsePressLeavesPinnedBrowseAndOtherPinsIntact() {
        let workspace = makeWorkspace(browseRoute: .left)
        for pinned in [RigPage.browser, .coach] {
            workspace.show(pinned, on: .left)
            workspace.setPagePinned(true, on: .left)
            workspace.overlay(.requests, on: .left)

            workspace.handle("S8_RIG press left down")
            XCTAssertEqual(workspace.overlayPage(.left), .requests)
            workspace.close(.left)
            XCTAssertEqual(workspace.page(.left), pinned)

            workspace.handle("S8_RIG press left up")
            workspace.handle("S8_RIG press left down")
            XCTAssertEqual(workspace.page(.left), pinned)
            XCTAssertEqual(workspace.pinnedPage(.left), pinned)
            workspace.handle("S8_RIG press left up")
        }
    }

    func testPinnedPageRefusesAutomaticBrowseOverlay() {
        let workspace = makeWorkspace(browseRoute: .left)
        workspace.setPagePinned(true, on: .left)
        workspace.handle("S8_RIG browse left 1")
        XCTAssertEqual(workspace.page(.left), .deck)
        XCTAssertTrue(workspace.overlay(.browser, on: .left))
        XCTAssertEqual(workspace.page(.left), .browser)
    }

    func testDeckSwitchDuringOverlayKeepsContext() {
        let workspace = makeWorkspace(browseRoute: .left)
        workspace.show(.deck, on: .left)
        workspace.handle("S8_RIG browse left 1")
        workspace.handle("S8_RIG deck left 3")
        XCTAssertEqual(workspace.page(.left), .browser)
        workspace.handle("S8_RIG deck left 1")
        workspace.close(.left)
        XCTAssertEqual(workspace.page(.left), .deck)
    }

    func testFollowingNeedsARealSelectorReport() {
        let workspace = makeWorkspace(browseRoute: .left)
        XCTAssertFalse(workspace.isFollowing(.left), "No selector report is not a followed selector")
        workspace.handle("S8_RIG deck left 3")
        XCTAssertTrue(workspace.isFollowing(.left))
        workspace.select(1, on: .left)
        XCTAssertFalse(workspace.isFollowing(.left))
        workspace.unpinDeck(on: .left)
        XCTAssertTrue(workspace.isFollowing(.left))

        workspace.handle("S8_RIG press left down")
        workspace.browseRoute = .right
        XCTAssertTrue(workspace.isFollowing(.left), "Browse ownership does not affect selectors")
        XCTAssertFalse(workspace.isPressed(.left), "Changing ownership forgets the old knob's press")

        workspace.handle("S8_RIG press right down")
        workspace.select(4, on: .right)
        workspace.resetBridgeControls()
        XCTAssertFalse(workspace.isFollowing(.left))
        XCTAssertEqual(workspace.deck(.left), 1, "The old bridge's physical position is no longer known")
        XCTAssertFalse(workspace.isPressed(.right))
        XCTAssertEqual(workspace.deck(.right), 4, "An explicit pin survives bridge restart")
    }

    func testBrowseOwnershipDefaultsToDjayAndOnlyExplicitAssignmentsPersist() {
        let defaults = makeDefaults()
        defaults.set(true, forKey: "DJRig.native")
        let first = RigWorkspace(defaults: defaults)
        XCTAssertEqual(first.browseRoute, .none, "The old both-knobs switch cannot assign a side")
        for route in [RigBrowseRoute.left, .right, .none] {
            first.browseRoute = route
            XCTAssertEqual(RigWorkspace(defaults: defaults).browseRoute, route)
        }
        defaults.set("both", forKey: RigWorkspace.browseRouteKey)
        XCTAssertEqual(RigWorkspace(defaults: defaults).browseRoute, .none)
    }
}
