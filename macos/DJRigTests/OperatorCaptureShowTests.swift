import AppKit
@testable import DJRig
import SwiftUI
import XCTest

/// Window-local shelf interactions; exported images are test-host renders, not live evidence.
@MainActor
final class OperatorCaptureShowTests: XCTestCase {
    private let showName = "Night session"
    private let picks: [ShowLayerKind: String] = [
        .rig: "House rig", .venue: "North room", .profile: "Club profile", .workspace: "Late set"
    ]
    private let conflict = "Alternate set"
    private let session = ShowCompositionView.ReviewSession()

    func testSelectingNamedLayersPreviewsInheritedAssignmentsAndAnActualConflict() throws {
        let rig = try OperatorRig()
        defer { rig.teardown() }
        let shows = rig.model.shows
        try seedShelf(shows)
        let live = shows.active
        let pending = try XCTUnwrap(shows.staged)
        var report: String?
        let host = makeHost(shows, locked: false) { report = $0 }
        defer { host.close() }
        let output = OperatorOutput()
        try selectNamedLayers(in: host)
        try host.click(75, 226)
        try assertInheritedPreview()
        XCTAssertTrue(session.canStage(locked: rig.model.isLocked))
        XCTAssertEqual(report, "")
        let ready = try capture(host, named: "show-layer-inherited-preview", into: output)

        try host.click(643, 111)
        XCTAssertNil(session.current, "changing a layer must invalidate the reviewed composition")
        try host.click(75, 226)
        let preview = try XCTUnwrap(session.current?.preview)
        XCTAssertEqual(preview.document.base.last?.name, "Workspace: Alternate set")
        XCTAssertTrue(preview.problems.contains { $0.contains("claimed by pad-main, alt-pad") })
        XCTAssertFalse(session.canStage(locked: rig.model.isLocked))
        XCTAssertEqual(report, "", "a conflict is visible in the preview, not a shelf load failure")
        let blocked = try capture(host, named: "show-layer-conflict-preview", into: output)
        XCTAssertNotEqual(ready.data, blocked.data)
        XCTAssertEqual(shows.active, live)
        XCTAssertEqual(shows.staged, pending)
    }

    func testLockedShowCanPreviewNamedLayersButCannotReplaceStagedShow() throws {
        let rig = try OperatorRig()
        defer { rig.teardown() }
        let shows = rig.model.shows
        try seedShelf(shows)
        let live = shows.active
        let pending = try XCTUnwrap(shows.staged)
        rig.model.preflight.lock()
        let host = makeHost(shows, locked: rig.model.isLocked) { _ in }
        defer { host.close() }
        try selectNamedLayers(in: host)
        try host.click(75, 226)
        try assertInheritedPreview()
        XCTAssertFalse(session.canStage(locked: rig.model.isLocked))
        let draft = try shows.composition(picks, name: showName)
        XCTAssertThrowsError(try shows.stageComposition(draft)) { XCTAssertEqual($0 as? ShowError, .locked) }
        XCTAssertEqual(shows.active, live)
        XCTAssertEqual(shows.staged, pending)
        _ = try capture(host, named: "show-layer-locked-preview", into: OperatorOutput())
    }

    private func makeHost(_ shows: RigShows, locked: Bool, report: @escaping (String) -> Void) -> OperatorHost {
        let reviewSession = session
        return OperatorHost(
            ShowCompositionView(shows: shows, locked: locked, report: report, session: reviewSession).padding(16),
            size: CGSize(width: 850, height: 650)
        )
    }

    private func seedShelf(_ shows: RigShows) throws {
        let rig = RigBinding(id: "pad-main", control: "left.button.2", scope: .device, match: "s8", native: "coach")
        var venue = rig
        venue.native = "requests"
        let profile = RigBinding(
            id: "profile-button", control: "right.button.6", scope: .profile, match: "club", native: "parkingLot"
        )
        let workspace = RigBinding(
            id: "workspace-button", control: "left.button.7", scope: .workspace, match: "late", native: "upNext"
        )
        var competing = rig
        competing.id = "alt-pad"
        competing.native = "deck"
        try save(.rig, ShowDocument(bindings: [rig]), in: shows)
        try save(.venue, ShowDocument(bindings: [venue]), in: shows)
        try save(.profile, ShowDocument(profile: "club", bindings: [profile]), in: shows)
        try save(.workspace, ShowDocument(workspace: "late", bindings: [workspace]), in: shows)
        try save(.workspace, ShowDocument(workspace: "alt", bindings: [competing]), named: conflict, in: shows)
        _ = try shows.importPackage(data: ShowArchive.encode(ShowDocument(name: "Performing show", bindings: [rig])))
        try shows.promote()
        _ = try shows.importPackage(data: ShowArchive.encode(ShowDocument(name: "Earlier staged show")))
    }

    private func save(_ kind: ShowLayerKind, _ record: ShowDocument, named: String? = nil, in shows: RigShows) throws {
        let name = try XCTUnwrap(named ?? picks[kind])
        _ = try shows.importPackage(data: ShowArchive.encode(record))
        try shows.saveLayer(kind, name: name)
        XCTAssertTrue(try shows.layerNames(kind).contains(name))
    }

    private func selectNamedLayers(in host: OperatorHost) throws {
        let field = try XCTUnwrap(editableField(in: host.view), "Show name is not editable")
        XCTAssertTrue(host.window.makeFirstResponder(field))
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        editor.insertText(showName, replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
        // Fixed 850-point host: first choice after None for rig, venue, profile; second for workspace.
        for column in [24, 230, 437] {
            try host.click(CGFloat(column), 111)
        }
        try host.click(643, 133)
    }

    private func editableField(in view: NSView) -> NSTextField? {
        guard !view.isHidden else { return nil }
        if let field = view as? NSTextField, field.isEditable {
            return field
        }
        return view.subviews.lazy.compactMap { self.editableField(in: $0) }.first
    }

    private func assertInheritedPreview() throws {
        let preview = try XCTUnwrap(session.current?.preview)
        XCTAssertEqual(preview.document.name, showName)
        XCTAssertEqual(preview.document.profile, "club")
        XCTAssertEqual(preview.document.workspace, "late")
        XCTAssertEqual(preview.document.base.map(\.name), [
            "Rig: House rig", "Venue: North room", "Profile: Club profile", "Workspace: Late set"
        ])
        XCTAssertTrue(preview.problems.isEmpty)
        let assignments = preview.assignments.joined(separator: "\n")
        XCTAssertTrue(assignments.contains("left.button.2 → requests [Night session › Venue: North room; pad-main]"))
        XCTAssertTrue(assignments.contains("right.button.6 → parkingLot [Night session › Profile: Club profile;"))
        XCTAssertTrue(assignments.contains("left.button.7 → upNext [Night session › Workspace: Late set;"))
        XCTAssertTrue(preview.changes.contains { $0.contains("Overridden: device s8: left.button.2 → coach") })
    }

    private func capture(
        _ host: OperatorHost, named name: String, into output: OperatorOutput
    ) throws -> OperatorImage {
        let image = try host.render()
        XCTAssertGreaterThanOrEqual(image.colors, 4, "\(name) rendered blank")
        try output.save(image, named: name)
        return image
    }
}
