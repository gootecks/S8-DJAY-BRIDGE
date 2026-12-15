import AppKit
@testable import DJRig
import S8Views
import SwiftUI
import XCTest

@MainActor
final class OperatorCaptureBrowserTests: XCTestCase {
    /// WorkspaceDeck gives its real operator bar at least 420 points.
    private static let panelBarSize = CGSize(width: 420, height: 56)

    func testSearchAndCancelRestoreTheExactRecordingAndWindow() async throws {
        let rig = try OperatorRig()
        defer { rig.teardown() }
        let workspace = makeWorkspace(rig)
        workspace.show(.browser, on: .left)
        await workspace.left.settle()
        workspace.browse(8, on: .left)
        let saved = try visibleList(workspace)
        XCTAssertEqual(try selectedID(saved), "selected-pressing")

        let browser = workspace.left
        let bar = OperatorHost(WorkspaceBar(workspace: workspace, side: .left), size: Self.panelBarSize)
        defer { bar.close() }
        let controls = OperatorHost(
            RigBrowserControls(browser: browser).buttonStyle(.borderless).controlSize(.small).font(.callout),
            size: Self.panelBarSize
        )
        defer { controls.close() }
        let output = OperatorOutput()
        try save(controls, named: "browser-controls", into: output)
        try save(bar, named: "browser-controls-compact", into: output)
        try enterSearch("other", into: bar, browser: browser)
        XCTAssertTrue(browser.isSearching)
        XCTAssertEqual(browser.query, "other")
        workspace.browse(1, on: .left)
        XCTAssertEqual(try selectedID(visibleList(workspace)), "other-mix")
        try save(controls, named: "browser-controls-search-preview", into: output)
        try save(bar, named: "browser-controls-compact-search", into: output)

        // The borderless Apply and Cancel buttons follow the text field in this compact host.
        let (_, frame) = try searchField(in: bar)
        try bar.click(frame.maxX + 62, bar.view.bounds.height - frame.midY)
        XCTAssertFalse(browser.isSearching)
        XCTAssertEqual(browser.query, "")
        XCTAssertEqual(try visibleList(workspace), saved, "cancel restores the exact row and scroll anchor")
        try save(controls, named: "browser-controls-cancelled", into: output)
        try output.finish()
    }

    private func makeWorkspace(_ rig: OperatorRig) -> RigWorkspace {
        let first = BrowserTrack(id: "first-pressing", title: "Night Drive", artist: "Local")
        let selected = BrowserTrack(id: "selected-pressing", title: "Night Drive", artist: "Local")
        let other = BrowserTrack(id: "other-mix", title: "Other Mix", artist: "Local")
        let filler = (1 ... 6).map { BrowserTrack(id: "fixture-\($0)", title: "Fixture \($0)") }
        let entries = RigCatalog.entries([first, other] + filler + [selected])
        let catalog = RigCatalog(tracks: entries, playlists: [], history: [], historyMissing: 0)
        let queues = RigQueues()
        return RigWorkspace(
            defaults: rig.defaults, left: RigBrowser(queues: queues, linked: nil, loader: { catalog }),
            right: RigBrowser(queues: queues, linked: nil, loader: { catalog })
        )
    }

    private func visibleList(_ workspace: RigWorkspace) throws -> RigList {
        try XCTUnwrap(workspace.input(.left, decks: [:]).list)
    }

    private func selectedID(_ list: RigList) throws -> String {
        let selection = try XCTUnwrap(list.selection)
        return try XCTUnwrap(list.rows.indices.contains(selection) ? list.rows[selection].id : nil)
    }

    private func save(_ host: OperatorHost, named name: String, into output: OperatorOutput) throws {
        let image = try host.render()
        XCTAssertGreaterThanOrEqual(image.colors, 4, "\(name) rendered blank")
        try output.save(image, named: name)
    }

    private func enterSearch(_ query: String, into host: OperatorHost, browser: RigBrowser) throws {
        let (field, frame) = try searchField(in: host)
        try click(frame, in: host)
        if field.currentEditor() == nil {
            // A nonactivating test panel may require local focus even after a mouse event.
            XCTAssertTrue(host.window.makeFirstResponder(field))
        }
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView, "Search did not acquire its field editor")
        XCTAssertTrue(editor.isFieldEditor)
        XCTAssertTrue(host.window.firstResponder === editor)
        editor.insertText(query, replacementRange: editor.selectedRange())
        XCTAssertTrue(host.settle { browser.query == query })
    }

    private func searchField(in host: OperatorHost) throws -> (NSTextField, CGRect) {
        let field = try XCTUnwrap(editableField(in: host.view), "Missing editable search field")
        let frame = field.convert(field.bounds, to: nil)
        assertFits(frame, named: "Search field", in: host)
        return (field, frame)
    }

    private func editableField(in view: NSView) -> NSTextField? {
        guard !view.isHidden else { return nil }
        if let field = view as? NSTextField, field.isEditable {
            return field
        }
        return view.subviews.lazy.compactMap { self.editableField(in: $0) }.first
    }

    private func click(_ frame: CGRect, in host: OperatorHost) throws {
        try host.click(frame.midX, host.view.bounds.height - frame.midY)
    }

    private func assertFits(_ frame: CGRect, named label: String, in host: OperatorHost) {
        XCTAssertFalse(frame.isEmpty, "\(label) has no hit area")
        let localFrame = host.view.convert(frame, from: nil)
        XCTAssertTrue(host.view.bounds.contains(localFrame), "\(label) is clipped at the compact operator width")
    }
}
