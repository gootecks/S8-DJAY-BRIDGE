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
        PerformanceSetup(model: rig.model, preflight: rig.model.preflight, tab: .constant(tab))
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

    func testLayoutStudioRendersTheWorkspaceAndTheNamedDocument() throws {
        let rig = try OperatorRig()
        defer { rig.teardown() }
        let workspace = rig.model.workspace
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("studio-capture-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LayoutLibraryStore(url: directory.appendingPathComponent("shelf.json"))
        let output = OperatorOutput()
        let size = CGSize(width: 1120, height: 720)
        let baseline = try capture(
            LayoutStudio(model: rig.model, workspace: workspace, libraryStore: store),
            size: size, name: "layout-studio-default", into: output
        )

        var layout = RigPageLayout.standard.withAccent("FFB832")
        layout.footerModule = .status
        let document = RigLayoutDocument(name: "NYE layout", layout: layout)
        workspace.layoutDocument = document
        let named = try capture(
            LayoutStudio(model: rig.model, workspace: workspace, libraryStore: store),
            size: size, name: "layout-studio", into: output
        )
        XCTAssertNotEqual(named.data, baseline.data)
        XCTAssertEqual(workspace.layoutDocument, document, "opening the composer must not change the performing layout")
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.url.path), "previewing must not write the shelf")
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

    private func panelImage(_ record: CapturedRecord) throws -> OperatorImage {
        let cgImage = try XCTUnwrap(record.bitmap.cgImage)
        let rep = NSBitmapImageRep(cgImage: cgImage)
        let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        return OperatorImage(data: data, colors: OperatorHost.colorCount(rep))
    }

    func testBrowserListAndPinsRenderOnBothPanels() async throws {
        let rig = try OperatorRig()
        defer { rig.teardown() }
        let workspace = makeWorkspace(rig)
        workspace.show(.coach, on: .right)
        let before = try captureWorkspace(workspace, decks: [:])
        workspace.select(3, on: .left)
        workspace.show(.browser, on: .left)
        await workspace.left.settle()
        XCTAssertEqual(workspace.left.status, "Local · Library · 3 tracks")
        workspace.left.query = "cafe"
        workspace.left.sort = .bpm
        XCTAssertEqual(workspace.left.status, "Local · Library · 2 of 3 tracks")
        let browser = workspace.input(.left, decks: [:])
        XCTAssertEqual(browser.deck.deck, 3)
        XCTAssertEqual(try XCTUnwrap(browser.list).rows.map(\.id), ["t1", "t0"])
        XCTAssertEqual(workspace.pinnedDeck(.left), 3)
        XCTAssertNil(workspace.pinnedDeck(.right))
        XCTAssertEqual(workspace.page(.right), .coach)

        let output = OperatorOutput()
        let after = try captureWorkspace(workspace, decks: [:])
        XCTAssertNotEqual(before[.left]?.bytes, after[.left]?.bytes, "the browser must change its own panel")
        XCTAssertEqual(before[.right]?.bytes, after[.right]?.bytes, "Coach must stay on the opposite panel")
        for (side, name) in [(PanelSide.left, "browser-panel-left"), (.right, "browser-panel-right")] {
            let image = try panelImage(XCTUnwrap(after[side]))
            XCTAssertGreaterThanOrEqual(image.colors, 4)
            try output.save(image, named: name)
        }
        _ = try capture(bars(workspace), size: CGSize(width: 900, height: 140), name: "browser-pins", into: output)
        try output.finish()
    }

    // MARK: Window-local mouse events

    func testPressingLockPerformanceLocksButUnlockOnlyOpensSetup() throws {
        let rig = try OperatorRig()
        defer { rig.teardown() }
        var opened: [PerformanceTab] = []
        let controls = RigLockButton(
            model: rig.model, preflight: rig.model.preflight, compact: false, openSetup: { opened.append($0) }
        )
        .frame(width: 200, height: 60)
        let host = OperatorHost(controls, size: CGSize(width: 200, height: 60))
        defer { host.close() }
        let output = OperatorOutput()
        try output.save(host.render(), named: "lock-before")
        XCTAssertFalse(rig.model.isLocked)

        try host.click(100, 30) // Lock performance
        XCTAssertTrue(rig.model.isLocked, "pressing the real button must lock")
        XCTAssertFalse(rig.model.canChangeLayout)
        try output.save(host.render(), named: "lock-after")

        try host.click(100, 30) // Unlock…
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
        let host = OperatorHost(view.environment(\.operatorTargetMarkers, true), size: Self.setupSize)
        defer { host.close() }
        let output = OperatorOutput()
        try output.save(host.render(), named: "assignment-list")
        try host.clickTarget("assignment-add")
        try host.clickTarget("assignment-learn")
        XCTAssertTrue(rig.model.controls.learning)
        try output.save(host.render(), named: "assignment-form")
        XCTAssertTrue(rig.model.shows.active.bindings.isEmpty, "adding a draft must not touch the live show")
        XCTAssertNil(rig.model.shows.staged, "adding a draft must not stage anything")

        try host.clickTarget("assignment-learn")
        XCTAssertFalse(rig.model.controls.learning)
        try output.finish()
    }

    func testPressingPinAndUnpinMovesTheDeckPinAndItsStoredValue() throws {
        let rig = try OperatorRig()
        defer { rig.teardown() }
        let workspace = makeWorkspace(rig)
        let host = OperatorHost(bars(workspace), size: CGSize(width: 900, height: 140))
        defer { host.close() }
        XCTAssertNil(workspace.pinnedDeck(.left))

        try host.click(23, 24) // Pin deck A
        XCTAssertEqual(workspace.pinnedDeck(.left), 1)
        XCTAssertEqual(makeWorkspace(rig).pinnedDeck(.left), 1, "a fresh workspace restores the same deck")
        XCTAssertNil(workspace.pinnedDeck(.right), "pinning one side must not pin the other")
        let output = OperatorOutput()
        try output.save(host.render(), named: "pin-pressed")

        try host.click(23, 24) // Unpin deck A
        XCTAssertNil(workspace.pinnedDeck(.left))
        XCTAssertNil(makeWorkspace(rig).pinnedDeck(.left), "a fresh workspace must follow again")
        try output.finish()
    }
}
