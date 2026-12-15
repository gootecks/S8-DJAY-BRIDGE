@testable import DJRig
import XCTest

@MainActor
final class ShowLayerTests: XCTestCase {
    private func makeStore() -> ShowArchiveStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("show-layers-\(UUID())")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return ShowArchiveStore(directory: url)
    }

    private func binding(_ id: String, button: Int, side: String = "left", device: String = "s8") -> RigBinding {
        RigBinding(id: id, control: "\(side).button.\(button)", scope: .device, match: device, native: "nextPage")
    }

    private func stage(_ document: ShowDocument, in shows: RigShows) throws {
        _ = try shows.importPackage(data: ShowArchive.encode(document))
    }

    func testFourSameNamedLayersKeepTheirOrderContextsAndInheritanceAfterReload() throws {
        let store = makeStore()
        let shows = RigShows(store: store)
        let factory = ShowDocument(name: "Factory", bindings: [binding("factory", button: 6)])
        for (kind, button) in zip(ShowLayerKind.allCases, [2, 3, 5, 7]) {
            try stage(ShowDocument(
                profile: "profile-\(kind.rawValue)", workspace: "workspace-\(kind.rawValue)",
                bindings: [binding("transport", button: button), binding(kind.rawValue, button: button, side: "right")],
                base: kind == .rig ? [factory] : []
            ), in: shows)
            try shows.saveLayer(kind, name: "Shared")
        }
        try shows.discardStaged()

        let reopened = RigShows(store: store)
        let choices: [ShowLayerKind: String] = [
            .workspace: "Shared", .venue: "Shared", .rig: "Shared", .profile: "Shared"
        ]
        for kind in choices.keys {
            XCTAssertEqual(try reopened.layerNames(kind), ["Shared"])
        }
        let draft = try reopened.composition(choices, name: "Night Show")
        XCTAssertEqual(draft.base.map(\.name), ["Rig: Shared", "Venue: Shared", "Profile: Shared", "Workspace: Shared"])
        XCTAssertEqual(draft.base.first?.base, [factory])
        XCTAssertEqual(draft.effective.profile, "profile-profile")
        XCTAssertEqual(draft.effective.workspace, "workspace-workspace")
        XCTAssertEqual(
            draft.effective.bindings.map(\.id), ["factory", "transport", "rig", "venue", "profile", "workspace"]
        )
        XCTAssertEqual(draft.effective.bindings.map(\.control), [
            "left.button.6", "left.button.7", "right.button.2", "right.button.3", "right.button.5", "right.button.7"
        ])
        XCTAssertNil(reopened.staged)
        try reopened.stageComposition(draft)
        XCTAssertEqual(reopened.active, ShowDocument())

        let pending = RigShows(store: store)
        XCTAssertEqual(pending.staged, draft)
        XCTAssertEqual(pending.active, ShowDocument())
        try pending.promote()
        let live = RigShows(store: store)
        XCTAssertNil(live.staged)
        XCTAssertEqual(live.resolved, draft.effective)
        XCTAssertEqual(try ShowArchive.decode(live.packageData(of: live.active)), draft)
    }

    func testConflictCanBePreviewedButNeverReplacesExistingStaging() throws {
        let store = makeStore()
        let shows = RigShows(store: store)
        try stage(ShowDocument(name: "First", bindings: [binding("first", button: 2)]), in: shows)
        try shows.saveLayer(.rig, name: "First")
        let second = ShowDocument(name: "Second", bindings: [binding("second", button: 2)])
        try stage(second, in: shows)
        try shows.saveLayer(.venue, name: "Second")

        let draft = try shows.composition([.rig: "First", .venue: "Second"], name: "Conflict")
        XCTAssertTrue(shows.conflicts(of: draft).contains { $0.contains("first") && $0.contains("second") })
        XCTAssertThrowsError(try shows.stageComposition(draft)) {
            guard case .invalid = $0 as? ShowError else { return XCTFail("Expected invalid composition, got \($0)") }
        }
        XCTAssertEqual(shows.staged, second)
        let reopened = RigShows(store: store)
        XCTAssertEqual(reopened.staged, second)
        XCTAssertEqual(reopened.active, ShowDocument())
    }

    func testDuplicateInvalidAndLinkedPathsCannotReplaceOrReadRecords() throws {
        let store = makeStore()
        let shows = RigShows(store: store)
        try shows.saveLayer(.rig, name: "Saved")
        try stage(ShowDocument(bindings: [binding("replacement", button: 3)]), in: shows)
        XCTAssertThrowsError(try shows.saveLayer(.rig, name: "Saved"))
        for invalid in ["../outside", "a/b", "a\\b", "a%2Fb", "..", "space ", "bad\n"] {
            XCTAssertThrowsError(try shows.saveLayer(.rig, name: invalid), invalid)
            XCTAssertThrowsError(try shows.composition([.rig: invalid], name: "Unsafe"), invalid)
        }
        let directory = store.directory.appendingPathComponent("layers", isDirectory: true)
        let rig = directory.appendingPathComponent("rig", isDirectory: true)
        let outside = store.directory.appendingPathComponent("outside.djrig")
        try ShowArchive.encode(ShowDocument(name: "Linked")).write(to: outside)
        try FileManager.default.createSymbolicLink(
            at: rig.appendingPathComponent("Linked.djrig"), withDestinationURL: outside
        )
        try FileManager.default.createSymbolicLink(
            at: directory.appendingPathComponent("venue"), withDestinationURL: rig
        )
        XCTAssertThrowsError(try shows.composition([.rig: "Linked"], name: "Unsafe"))
        XCTAssertThrowsError(try shows.saveLayer(.venue, name: "Redirected"))
        XCTAssertEqual(try shows.layerNames(.rig), ["Saved"])
        XCTAssertTrue(try shows.composition([.rig: "Saved"], name: "Original").effective.bindings.isEmpty)
    }

    func testReloadRejectsCorruptOrOversizedLocalLayer() throws {
        let store = makeStore()
        let shows = RigShows(store: store)
        try shows.saveLayer(.profile, name: "Edited")
        let file = store.directory.appendingPathComponent("layers/profile/Edited.djrig")
        let data = Data(#"{"schema":"djrig-show/1","version":1,"name":"Edited","script":"unexpected"}"#.utf8)
        try data.write(to: file)
        XCTAssertThrowsError(try shows.composition([.profile: "Edited"], name: "Broken"))
        try Data(repeating: 32, count: ShowLimits.packageBytes + 1).write(to: file)
        XCTAssertThrowsError(try shows.composition([.profile: "Edited"], name: "Oversized")) {
            guard case .tooLarge = $0 as? ShowError else { return XCTFail("Expected size limit, got \($0)") }
        }
    }

    func testUnresolvedEquipmentBlocksStagePromotionAndRevisionRestore() throws {
        let store = makeStore()
        let shows = RigShows(store: store)
        let guest = ShowDocument(
            name: "Guest", bindings: [binding("guest", button: 2, device: "guest-pad")],
            equipment: [ShowEquipment(id: "guest-pad", kind: "pads", label: "Guest")]
        )
        try stage(guest, in: shows)
        try shows.saveLayer(.venue, name: "Guest")
        try shows.discardStaged()
        let draft = try shows.composition([.venue: "Guest"], name: "Guest show")
        XCTAssertThrowsError(try shows.stageComposition(draft)) {
            XCTAssertEqual($0 as? ShowError, .unresolvedEquipment(["guest-pad"]))
        }
        XCTAssertNil(shows.staged)
        shows.knownEquipment.insert("guest-pad")
        try shows.stageComposition(draft)
        shows.knownEquipment.remove("guest-pad")
        XCTAssertThrowsError(try shows.promote()) {
            XCTAssertEqual($0 as? ShowError, .unresolvedEquipment(["guest-pad"]))
        }
        XCTAssertEqual(shows.staged, draft)
        shows.knownEquipment.insert("guest-pad")
        try shows.promote()
        try stage(ShowDocument(), in: shows)
        try shows.promote()
        let revision = try XCTUnwrap(shows.revisions.first)
        XCTAssertEqual(try shows.revisionDocument(revision.id), draft)

        let reopened = RigShows(store: store)
        try stage(ShowDocument(name: "Next"), in: reopened)
        XCTAssertThrowsError(try reopened.restore(revision: revision.id)) {
            XCTAssertEqual($0 as? ShowError, .unresolvedEquipment(["guest-pad"]))
        }
        XCTAssertEqual(reopened.active, ShowDocument())
        XCTAssertEqual(reopened.staged?.name, "Next")
        XCTAssertEqual(reopened.revisions, shows.revisions)
    }

    func testLockAllowsReadingButNoLayerStageOrInstallMutation() throws {
        let store = makeStore()
        let shows = RigShows(store: store)
        try shows.saveLayer(.rig, name: "Baseline")
        try shows.stageComposition(shows.composition([.rig: "Baseline"], name: "First"))
        try shows.promote()
        let revision = try XCTUnwrap(shows.revisions.first)
        let next = try shows.composition([.rig: "Baseline"], name: "Next")
        try shows.stageComposition(next)
        shows.isLocked = { true }

        XCTAssertEqual(try shows.layerNames(.rig), ["Baseline"])
        XCTAssertEqual(try shows.composition([.rig: "Baseline"], name: "Next"), next)
        XCTAssertEqual(try shows.revisionDocument(revision.id), ShowDocument())
        XCTAssertThrowsError(try shows.saveLayer(.venue, name: "Locked")) {
            XCTAssertEqual($0 as? ShowError, .locked)
        }
        XCTAssertThrowsError(try shows.stageComposition(ShowDocument())) {
            XCTAssertEqual($0 as? ShowError, .locked)
        }
        XCTAssertThrowsError(try shows.promote()) { XCTAssertEqual($0 as? ShowError, .locked) }
        XCTAssertThrowsError(try shows.restore(revision: revision.id)) { XCTAssertEqual($0 as? ShowError, .locked) }
        XCTAssertEqual(shows.active.name, "First")
        XCTAssertEqual(shows.staged, next)
        XCTAssertEqual(try shows.layerNames(.venue), [])
    }

    func testFailedStagingWriteKeepsPreviouslyPersistedDocumentAndLegacySlots() throws {
        let store = makeStore()
        let file = store.directory.appendingPathComponent("staged.json")
        let moved = store.directory.appendingPathComponent("backup.json")
        let sidecar = store.directory.appendingPathComponent("staged-unresolved.json")
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        let prior = ShowDocument(name: "Legacy")
        try ShowArchive.encode(prior).write(to: file)
        try JSONEncoder().encode(["pending-pad"]).write(to: sidecar)
        let shows = RigShows(store: store)
        XCTAssertEqual(shows.staged, prior)
        XCTAssertEqual(shows.unresolvedEquipment, ["pending-pad"])

        try FileManager.default.moveItem(at: file, to: moved)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        try Data([1]).write(to: file.appendingPathComponent("blocker"))
        XCTAssertThrowsError(try shows.stageComposition(ShowDocument(name: "New")))
        XCTAssertEqual(shows.staged, prior)
        XCTAssertEqual(shows.unresolvedEquipment, ["pending-pad"])
        try FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: moved, to: file)

        let reopened = RigShows(store: store)
        XCTAssertEqual(reopened.staged, prior)
        XCTAssertThrowsError(try reopened.promote()) {
            XCTAssertEqual($0 as? ShowError, .unresolvedEquipment(["pending-pad"]))
        }
        let replacement = ShowDocument(name: "Replacement")
        try reopened.stageComposition(replacement)
        let updated = RigShows(store: store)
        XCTAssertEqual(updated.staged, replacement)
        XCTAssertTrue(updated.unresolvedEquipment.isEmpty, "legacy slots must not attach to the new record")
    }
}
