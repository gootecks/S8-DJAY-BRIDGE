import AppKit
@testable import DJRig
import S8Views
import SwiftUI
import XCTest

@MainActor
final class OperatorCaptureStudioTests: XCTestCase {
    func testSimulatedLayoutPreviewDoesNotApplyRestoredDraftOnCancel() throws {
        let rig = try OperatorRig()
        defer { rig.teardown() }
        let workspace = rig.model.workspace
        let performing = RigLayoutDocument(name: "Performing layout", layout: .standard)
        rig.model.setLayoutDocument(performing)
        let originalInputs = panelInputs(rig)
        let originalDefaults = rig.defaults.data(forKey: RigWorkspace.documentKey)

        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("studio-preview-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LayoutLibraryStore(url: folder.appendingPathComponent("shelf.json"))
        var layout = RigPageLayout.standard.withAccent("FFB832")
        layout.footerModule = .hidden
        let previous = RigLayoutDocument(name: "Amber draft", layout: layout)
        _ = try store.remember(previous)

        var closeRequests = 0
        var draftName = ""
        let studio = LayoutStudio(
            model: rig.model, workspace: workspace, libraryStore: store, initialSimulation: .playing,
            close: { closeRequests += 1 }
        )
        .onPreferenceChange(RigDraftKey.self) { draftName = $0 }
        .environment(\.operatorTargetMarkers, true)
        let host = OperatorHost(studio, size: CGSize(width: 730, height: 400))
        defer { host.close() }
        XCTAssertNil(host.window.attachedSheet)
        XCTAssertTrue(draftName.isEmpty)

        let output = OperatorOutput()
        try restoreDraft(host, output: output)
        XCTAssertEqual(draftName, "Layout Studio draft", "the shell must be able to guard navigation")
        XCTAssertEqual(workspace.layoutDocument, performing)
        XCTAssertEqual(panelInputs(rig), originalInputs)

        try host.clickTarget("studio.cancel")
        XCTAssertTrue(host.settle { closeRequests == 1 })
        XCTAssertEqual(draftName, "Layout Studio draft", "Cancel must leave the draft intact for the shell's guard")
        XCTAssertEqual(workspace.layoutDocument, performing)
        XCTAssertEqual(panelInputs(rig), originalInputs)
        XCTAssertEqual(rig.defaults.data(forKey: RigWorkspace.documentKey), originalDefaults)
        XCTAssertEqual(try store.load().previous, previous)
    }

    private func panelInputs(_ rig: OperatorRig) -> [RigPageInput] {
        [PanelSide.left, .right].map {
            rig.model.workspace.input($0, decks: rig.model.panels.readout.decks)
        }
    }

    private func restoreDraft(_ host: OperatorHost, output: OperatorOutput) throws {
        let baseline = try panelImage(host)
        try selectSection("Library", in: host)
        XCTAssertTrue(host.settle { self.fieldValue("Performing layout", in: host.view) })
        try output.save(host.render(), named: "studio-library")
        try host.clickTarget("studio.restore")
        XCTAssertTrue(host.settle { self.fieldValue("Amber draft", in: host.view) })
        try selectSection("Page", in: host)
        XCTAssertTrue(host.settle { self.fieldValue("FFB832", in: host.view) })
        XCTAssertNotEqual(try panelImage(host), baseline, "The restored draft must redraw the panel")
        let image = try host.render()
        XCTAssertGreaterThanOrEqual(image.colors, 4)
        try output.save(image, named: "layout-studio-preview")
    }

    private func fieldValue(_ value: String, in view: NSView) -> Bool {
        if let field = view as? NSTextField, field.stringValue == value {
            return true
        }
        return view.subviews.contains { fieldValue(value, in: $0) }
    }

    private func selectSection(_ title: String, in host: OperatorHost) throws {
        let control = try XCTUnwrap(subview(in: host.view, matching: { (control: NSSegmentedControl) in
            (0 ..< control.segmentCount).contains { control.label(forSegment: $0) == title }
        }), "Missing Studio inspector section \(title)")
        let index = try XCTUnwrap((0 ..< control.segmentCount).first { control.label(forSegment: $0) == title })
        control.selectedSegment = index
        XCTAssertTrue(control.sendAction(control.action, to: control.target))
    }

    private func subview<Control: NSView>(in view: NSView, matching: (Control) -> Bool) -> Control? {
        if let control = view as? Control, matching(control) {
            return control
        }
        for child in view.subviews {
            if let found = subview(in: child, matching: matching) {
                return found
            }
        }
        return nil
    }

    private func panelImage(_ host: OperatorHost) throws -> Data {
        let frame = try XCTUnwrap(host.targetFrame("studio.preview"))
        let bounds = host.view.convert(frame, from: nil).intersection(host.view.bounds)
        XCTAssertFalse(bounds.isEmpty, "The panel preview must be visible at the minimum pane size")
        let bitmap = try XCTUnwrap(host.view.bitmapImageRepForCachingDisplay(in: bounds))
        host.view.cacheDisplay(in: bounds, to: bitmap)
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }
}
