@testable import DJRig
import XCTest

@MainActor
final class ShowCompositionTests: XCTestCase {
    private func makeShows() -> RigShows {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("composition-\(UUID())")
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return RigShows(store: ShowArchiveStore(directory: directory))
    }

    private func binding(_ id: String, _ button: Int, _ action: String, match: String = "s8") -> RigBinding {
        RigBinding(id: id, control: "left.button.\(button)", scope: .device, match: match, native: action)
    }

    func testPreviewUsesEffectiveClaimsAndShowsInheritedSourcesAndOverrides() throws {
        let shows = makeShows()
        let live = ShowDocument(name: "Live", bindings: [
            binding("same", 2, "nextPage"), binding("removed", 3, "previousPage"), binding("old-id", 8, "close")
        ])
        try shows.stageComposition(live)
        try shows.promote()

        let rig = ShowDocument(name: "Rig: Main", bindings: [binding("same", 2, "nextPage")])
        let venue = ShowDocument(name: "Venue: Loft", bindings: [
            binding("same", 2, "browser"), binding("added", 5, "nextPage"), binding("new-id", 8, "close")
        ])
        let draft = ShowDocument(name: "Saturday", base: [rig, venue])
        let changes = shows.changes(in: draft)
        XCTAssertEqual(changes.count, 4)
        XCTAssertTrue(changes.contains {
            $0.hasPrefix("Changed:") && $0.contains("nextPage") && $0.contains("browser")
                && $0.contains("Venue: Loft")
        })
        XCTAssertTrue(changes.contains { $0.hasPrefix("Removed:") && $0.contains("left.button.3") })
        XCTAssertTrue(changes.contains { $0.hasPrefix("Added:") && $0.contains("left.button.5") })
        XCTAssertTrue(changes.contains {
            $0.hasPrefix("Overridden:") && $0.contains("Rig: Main") && $0.contains("Venue: Loft")
        })
        XCTAssertFalse(changes.contains { $0.contains("left.button.8") }, "A renamed binding still does the same thing")

        let preview = ShowPreview(document: draft, shows: shows)
        XCTAssertEqual(preview.assignments.count, 3)
        XCTAssertTrue(preview.assignments.contains {
            $0.contains("left.button.2 → browser") && $0.contains("Venue: Loft")
        })
        XCTAssertFalse(preview.assignments.contains { $0.contains("Rig: Main") })
        XCTAssertEqual(shows.active, live)
        XCTAssertNil(shows.staged)
    }

    func testLiveSummaryCountsEffectiveControlsAndMacrosAfterPromotion() throws {
        let shows = makeShows()
        let rig = ShowDocument(
            name: "Rig: Main", bindings: [binding("page", 5, "nextPage")],
            macros: [RigMacro(id: "reveal", steps: [.native("nextPage")])]
        )
        let venue = ShowDocument(name: "Venue: Loft", bindings: [binding("queue", 6, "queue")])
        let profile = ShowDocument(name: "Profile: Guest", bindings: [binding("page", 5, "previousPage")])
        let workspace = ShowDocument(
            name: "Workspace: Booth", bindings: [binding("page", 5, "browser")],
            macros: [RigMacro(id: "reveal", steps: [.native("browser")])]
        )
        let draft = ShowDocument(name: "Saturday", profile: "Guest", workspace: "Booth", base: [
            rig, venue, profile, workspace
        ])

        try shows.stageComposition(draft)
        XCTAssertEqual(shows.liveSummary, "Profile default · Workspace default · 0 controls · 0 macros")

        try shows.promote()
        XCTAssertEqual(shows.liveSummary, "Profile Guest · Workspace Booth · 2 controls · 1 macros")
        XCTAssertEqual(shows.active, draft, "The promoted show still stores layers rather than flattened assignments")
    }

    func testConflictingLayerClaimsCanBePreviewedButCannotReplaceExistingStage() throws {
        let shows = makeShows()
        try shows.stageComposition(ShowDocument(bindings: [binding("rig-pad", 2, "nextPage")]))
        try shows.saveLayer(.rig, name: "Main")
        try shows.stageComposition(ShowDocument(bindings: [binding("venue-pad", 2, "previousPage")]))
        try shows.saveLayer(.venue, name: "Loft")
        let staged = try XCTUnwrap(shows.staged)
        let live = shows.active

        let draft = try shows.composition([.rig: "Main", .venue: "Loft"], name: "Conflict")
        let preview = ShowPreview(document: draft, shows: shows)
        XCTAssertFalse(preview.canApply)
        XCTAssertTrue(preview.problems.contains { $0.contains("rig-pad") && $0.contains("venue-pad") })
        XCTAssertTrue(preview.changes.contains { $0.hasPrefix("Ambiguous:") && $0.contains("left.button.2") })
        XCTAssertThrowsError(try shows.stageComposition(draft)) {
            guard case .invalid = $0 as? ShowError else { return XCTFail("Expected invalid claims, got \($0)") }
        }
        XCTAssertEqual(shows.staged, staged)
        XCTAssertEqual(shows.active, live)
    }

    func testUnresolvedEquipmentCannotReplaceStageAndLockBlocksValidComposition() throws {
        let shows = makeShows()
        let existing = ShowDocument(name: "Existing", bindings: [binding("existing", 2, "nextPage")])
        try shows.stageComposition(existing)
        let unknown = ShowDocument(
            name: "Unknown", bindings: [binding("pad", 5, "nextPage", match: "venue-pad")],
            equipment: [ShowEquipment(id: "venue-pad", kind: "controller", label: "Venue pads")]
        )
        let preview = ShowPreview(document: unknown, shows: shows)
        XCTAssertEqual(preview.openSlots, ["venue-pad"])
        XCTAssertFalse(preview.canApply)
        XCTAssertThrowsError(try shows.stageComposition(unknown)) {
            XCTAssertEqual($0 as? ShowError, .unresolvedEquipment(["venue-pad"]))
        }

        shows.isLocked = { true }
        let draft = ShowDocument(name: "Valid", bindings: [binding("valid", 5, "previousPage")])
        XCTAssertThrowsError(try shows.stageComposition(draft)) { XCTAssertEqual($0 as? ShowError, .locked) }
        XCTAssertEqual(shows.staged, existing)
        XCTAssertTrue(shows.active.bindings.isEmpty)
    }
}
