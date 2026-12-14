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
        let workspace = RigWorkspace(defaults: makeDefaults())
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

    func testOnlyOwnedBrowseKnobOpensAndDismissesItsOverlay() {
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
            XCTAssertEqual(workspace.page(side), .deck)
            workspace.handle("S8_RIG press \(side.workspaceName) up")
            XCTAssertFalse(workspace.isPressed(side))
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
