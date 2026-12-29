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

        var dismissed = false
        let host = OperatorHost(
            StudioPresentation(model: rig.model, store: store, didDismiss: { dismissed = true }),
            size: CGSize(width: 920, height: 560)
        )
        defer { host.close() }
        XCTAssertTrue(host.settle(limit: 1) { host.window.attachedSheet?.contentView != nil })
        let sheet = try XCTUnwrap(host.window.attachedSheet)
        defer {
            if host.window.attachedSheet === sheet {
                host.window.endSheet(sheet)
            }
        }
        sheet.alphaValue = 0
        sheet.sharingType = .none
        sheet.ignoresMouseEvents = true
        let studio = try XCTUnwrap(sheet.contentView)

        let preview = try restoreDraft(in: studio, host: host)
        XCTAssertEqual(workspace.layoutDocument, performing)
        XCTAssertEqual(panelInputs(rig), originalInputs)

        try press(sheet.frame.width - 110, sheet.frame.height - 26, in: sheet) // Cancel in the pinned footer.
        XCTAssertTrue(host.settle(limit: 1) { dismissed && host.window.attachedSheet == nil })
        XCTAssertEqual(workspace.layoutDocument, performing)
        XCTAssertEqual(panelInputs(rig), originalInputs)
        XCTAssertEqual(rig.defaults.data(forKey: RigWorkspace.documentKey), originalDefaults)
        XCTAssertEqual(try store.load().previous, previous)

        let image = try preview.operatorImage()
        XCTAssertGreaterThanOrEqual(image.colors, 4)
        try OperatorOutput().save(image, named: "layout-studio-preview")
    }

    private func panelInputs(_ rig: OperatorRig) -> [RigPageInput] {
        [PanelSide.left, .right].map {
            rig.model.workspace.input($0, decks: rig.model.panels.readout.decks)
        }
    }

    private func restoreDraft(in studio: NSView, host: OperatorHost) throws -> Frame {
        let sheet = try XCTUnwrap(studio.window)
        let baseline = try Frame(studio)
        try press(687, 62, in: sheet) // Library tab.
        XCTAssertTrue(host.settle { self.fieldValue("Performing layout", in: studio) })
        try OperatorOutput().save(Frame(studio).operatorImage(), named: "studio-library")
        try press(605, 248, in: sheet) // Restore Previous Layout in Saved Layouts.
        XCTAssertTrue(host.settle { self.fieldValue("Amber draft", in: studio) })
        try press(541, 62, in: sheet) // Page tab.
        XCTAssertTrue(host.settle { self.fieldValue("FFB832", in: studio) })
        let preview = try Frame(studio)
        XCTAssertNotEqual(try preview.panelInterior(), try baseline.panelInterior(),
                          "The restored draft must redraw the panel")
        return preview
    }

    private func fieldValue(_ value: String, in view: NSView) -> Bool {
        if let field = view as? NSTextField, field.stringValue == value {
            return true
        }
        return view.subviews.contains { fieldValue(value, in: $0) }
    }

    private func press(_ column: CGFloat, _ row: CGFloat, in window: NSWindow) throws {
        let point = NSPoint(x: column, y: window.frame.height - row)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1
            ))
            window.sendEvent(event)
        }
    }

    @MainActor
    private struct StudioPresentation: View {
        let model: RigModel
        let store: LayoutLibraryStore
        let didDismiss: () -> Void
        @State private var presented = false

        var body: some View {
            Color.clear
                .onAppear { presented = true }
                .sheet(isPresented: $presented, onDismiss: didDismiss) {
                    LayoutStudio(
                        model: model, workspace: model.workspace, libraryStore: store, initialSimulation: .playing
                    )
                    .background(Color(nsColor: .windowBackgroundColor))
                }
        }
    }

    @MainActor
    private struct Frame {
        let bitmap: NSBitmapImageRep

        init(_ view: NSView) throws {
            view.layoutSubtreeIfNeeded()
            bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
        }

        func panelInterior() throws -> Data {
            let image = try XCTUnwrap(bitmap.cgImage)
            let scale = CGFloat(image.width) / bitmap.size.width
            // Interior of the fixed 480×272 panel; exclude its caption, controls, and feedback.
            let rect = CGRect(x: 32 * scale, y: 110 * scale, width: 436 * scale, height: 190 * scale)
            let crop = try XCTUnwrap(image.cropping(to: rect))
            return try XCTUnwrap(NSBitmapImageRep(cgImage: crop).representation(using: .png, properties: [:]))
        }

        func operatorImage() throws -> OperatorImage {
            let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            return OperatorImage(data: data, colors: OperatorHost.colorCount(bitmap))
        }
    }
}
