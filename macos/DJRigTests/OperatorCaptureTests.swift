import AppKit
@testable import DJRig
import S8Views
import SwiftUI
import XCTest

/// Renders the real operator views in a private window and, only when `RIG_OPERATOR_CAPTURE_OUTPUT` names a
/// folder, saves PNGs there. Everything is isolated: fake MIDI, a temporary show folder, a private defaults
/// suite. These are test-host renders, not live hardware proof.
@MainActor
final class OperatorCaptureTests: XCTestCase {
    private static let setupSize = CGSize(width: 900, height: 560)

    private func capture(
        _ content: some View, size: CGSize, name: String, into output: OperatorOutput
    ) throws -> OperatorImage {
        let host = OperatorHost(content, size: size)
        defer { host.close() }
        let image = try host.render()
        XCTAssertGreaterThanOrEqual(image.colors, 4, "\(name) rendered blank")
        try output.save(image, named: name)
        return image
    }

    private func setup(_ rig: OperatorRig, _ tab: PerformanceTab) -> some View {
        PerformanceSetup(model: rig.model, preflight: rig.model.preflight, tab: .constant(tab), close: {})
    }

    // MARK: Devices, Assignments, Shows

    func testSetupTabsRenderAndTheLockChangesEachOne() throws {
        let rig = try OperatorRig()
        defer { rig.teardown() }
        rig.connectDevices()
        try rig.seedShows()
        let items = rig.model.preflight.items
        XCTAssertEqual(items.first { $0.id == "launchpad" }?.status, .ready)
        XCTAssertEqual(items.first { $0.id == "daw" }?.status, .pending)
        XCTAssertEqual(rig.model.shows.staged?.bindings.count, 2)
        XCTAssertEqual(rig.model.shows.active.bindings.count, 1)
        XCTAssertEqual(rig.model.shows.revisions.count, 1)

        let output = OperatorOutput()
        var open: [PerformanceTab: OperatorImage] = [:]
        for tab in PerformanceTab.allCases {
            open[tab] = try capture(setup(rig, tab), size: Self.setupSize, name: "setup-\(tab.rawValue.lowercased())",
                                    into: output)
        }
        XCTAssertEqual(Set(open.values.map(\.data)).count, PerformanceTab.allCases.count, "tabs must differ")

        rig.model.preflight.lock()
        XCTAssertTrue(rig.model.isLocked)
        XCTAssertThrowsError(try rig.model.shows.discardStaged())
        XCTAssertNotNil(rig.model.shows.staged, "a locked show must keep its staged preview")
        for tab in PerformanceTab.allCases {
            let locked = try capture(
                setup(rig, tab), size: Self.setupSize, name: "setup-\(tab.rawValue.lowercased())-locked", into: output
            )
            XCTAssertNotEqual(locked.data, open[tab]?.data, "\(tab.rawValue) looked the same locked")
        }
        try output.finish()
    }

    // MARK: Layout Studio

    func testLayoutStudioRendersTheSampleAndTheNamedDocument() throws {
        let rig = try OperatorRig()
        defer { rig.teardown() }
        let sample = rig.model.workspace.input(.left, decks: [:])
        let document = RigLayoutDocument(name: "NYE layout", layout: .standard)
        let studio = LayoutStudio(document: .constant(document), sample: sample)
        let output = OperatorOutput()
        _ = try capture(studio, size: CGSize(width: 1120, height: 720), name: "layout-studio", into: output)

        try output.finish()
    }

    // MARK: Browser and pins

    private func makeWorkspace(_ rig: OperatorRig) -> RigWorkspace {
        let box = OperatorCatalogBox()
        let make = { RigBrowser(queues: RigQueues(), linked: nil, loader: { box.catalog }, window: 6) }
        return RigWorkspace(defaults: rig.defaults, left: make(), right: make())
    }

    private func bars(_ workspace: RigWorkspace) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            WorkspaceBar(workspace: workspace, side: .left)
            WorkspaceBar(workspace: workspace, side: .right)
            Spacer()
        }
        .padding(16)
    }

    private func panelImage(_ workspace: RigWorkspace) throws -> OperatorImage {
        let input = workspace.input(.left, decks: [:])
        let cgImage = try XCTUnwrap(RigPageRenderer.render(input).cgImage)
        let rep = NSBitmapImageRep(cgImage: cgImage)
        let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        return OperatorImage(data: data, colors: OperatorHost.colorCount(rep))
    }

    func testBrowserListAndPinsRenderOnBothPanels() async throws {
        let rig = try OperatorRig()
        defer { rig.teardown() }
        let workspace = makeWorkspace(rig)
        let before = try panelImage(workspace)
        workspace.show(.browser, on: .left)
        workspace.select(3, on: .left)
        workspace.left.open()
        await workspace.left.settle()
        XCTAssertEqual(workspace.left.status, "3 tracks")
        workspace.left.query = "cafe"
        XCTAssertEqual(workspace.left.status, "2 of 3 tracks")
        XCTAssertEqual(workspace.pinnedDeck(.left), 3)
        XCTAssertNil(workspace.pinnedDeck(.right))

        let output = OperatorOutput()
        let after = try panelImage(workspace)
        XCTAssertNotEqual(before.data, after.data, "the browser page must change the drawn panel")
        XCTAssertGreaterThanOrEqual(after.colors, 4)
        try output.save(after, named: "browser-panel-left")
        _ = try capture(bars(workspace), size: CGSize(width: 900, height: 140), name: "browser-pins", into: output)
        try output.finish()
    }

    // MARK: Window-local mouse events

    func testPressingLockPerformanceLocksButUnlockOnlyOpensSetup() throws {
        let rig = try OperatorRig()
        defer { rig.teardown() }
        var opened: [PerformanceTab] = []
        let controls = PerformanceControls(
            model: rig.model, hardware: rig.model.hardware, preflight: rig.model.preflight, failure: nil,
            requestStart: {}, openSetup: { opened.append($0) }
        )
        let host = OperatorHost(controls, size: CGSize(width: 900, height: 200))
        defer { host.close() }
        let output = OperatorOutput()
        try output.save(host.render(), named: "lock-before")
        XCTAssertFalse(rig.model.isLocked)

        try host.click(820, 63) // Lock performance
        XCTAssertTrue(rig.model.isLocked, "pressing the real button must lock")
        XCTAssertFalse(rig.model.canChangeLayout)
        try output.save(host.render(), named: "lock-after")

        try host.click(850, 63) // Unlock…
        XCTAssertEqual(opened, [.devices])
        XCTAssertTrue(rig.model.isLocked, "the lock bar must never unlock by itself")
        try output.finish()
    }

    func testPressingLearnAndCancelKeepsTheLiveShowIntact() throws {
        let rig = try OperatorRig()
        defer { rig.teardown() }
        let view = AssignmentView(
            controls: rig.model.controls, shows: rig.model.shows, preflight: rig.model.preflight,
            workspace: rig.model.workspace
        )
        let host = OperatorHost(view, size: Self.setupSize)
        defer { host.close() }
        let output = OperatorOutput()
        try output.save(host.render(), named: "assignment-list")
        try host.click(40, 28) // Add
        try host.click(100, 28) // Learn
        XCTAssertTrue(rig.model.controls.learning)
        try output.save(host.render(), named: "assignment-form")
        XCTAssertTrue(rig.model.shows.active.bindings.isEmpty, "adding a draft must not touch the live show")
        XCTAssertNil(rig.model.shows.staged, "adding a draft must not stage anything")

        try host.click(100, 28) // Cancel Learn
        XCTAssertFalse(rig.model.controls.learning)
        try output.finish()
    }

    func testPressingPinAndUnpinMovesTheDeckPinAndItsStoredValue() throws {
        let rig = try OperatorRig()
        defer { rig.teardown() }
        let workspace = makeWorkspace(rig)
        let host = OperatorHost(bars(workspace), size: CGSize(width: 900, height: 140))
        defer { host.close() }
        let key = try XCTUnwrap(RigWorkspace.pinKeys[.left])
        XCTAssertNil(workspace.pinnedDeck(.left))
        XCTAssertEqual(rig.defaults.integer(forKey: key), 0)

        try host.click(23, 24) // Pin deck A
        XCTAssertEqual(workspace.pinnedDeck(.left), 1)
        XCTAssertEqual(rig.defaults.integer(forKey: key), 1)
        XCTAssertNil(workspace.pinnedDeck(.right), "pinning one side must not pin the other")
        let output = OperatorOutput()
        try output.save(host.render(), named: "pin-pressed")

        try host.click(23, 24) // Unpin deck A
        XCTAssertNil(workspace.pinnedDeck(.left))
        XCTAssertEqual(rig.defaults.integer(forKey: key), 0)
        try output.finish()
    }
}
