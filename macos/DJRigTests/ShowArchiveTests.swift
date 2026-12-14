@testable import DJRig
import S8Views
import XCTest

@MainActor
final class ShowArchiveTests: XCTestCase {
    private func makeShows(now: @escaping () -> Date = Date.init) -> (RigShows, URL) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("shows-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return (RigShows(store: ShowArchiveStore(directory: url), now: now), url)
    }

    private func binding(_ id: String, control: String = "left.button.2", match: String = "*") -> RigBinding {
        RigBinding(id: id, control: control, scope: .device, match: match, native: "nextPage")
    }

    private func package(_ doc: ShowDocument) throws -> Data {
        try ShowArchive.encode(doc)
    }

    private func device(_ slot: String) -> ShowDocument {
        ShowDocument(
            name: "Venue", bindings: [binding("pad", match: slot)],
            equipment: [ShowEquipment(id: slot, kind: "pad-controller", label: "Pads")]
        )
    }

    func testFileExportAndImportKeepTheShowAndStageEquipmentResolution() throws {
        let (source, directory) = makeShows()
        let (target, _) = makeShows()
        let slot = "guest-pads"
        source.knownEquipment.insert(slot)
        let assignment = RigBinding(control: "left.button.2", scope: .device, match: slot, native: "macro:intro")
        let intro = RigMacro(id: "intro", steps: [
            .branch(RigCondition(fact: .workspace, value: "main"), then: [.native("nextPage")], otherwise: [.delay(1)])
        ])
        let doc = ShowDocument(
            name: "NYE", profile: "resident", workspace: "main", bindings: [assignment], macros: [intro],
            layout: RigLayoutDocument(name: "Main [On Air]", layout: .standard),
            equipment: [ShowEquipment(id: slot, kind: "pad-controller", label: "Guest Pads")],
            visuals: [ShowVisual(name: "Intro", theme: "gold", asset: "logo.png")],
            assets: [
                ShowAsset(name: "logo.png", mime: "image/png", data: ShowImageFixture.png),
                ShowAsset(name: "card.jpg", mime: "image/jpeg", data: ShowImageFixture.jpeg)
            ],
            base: [ShowDocument(name: "Venue", themes: [ShowTheme(name: "gold", accent: "#FFCC00", background: nil)])]
        )
        _ = try source.importPackage(data: package(doc))
        try source.promote()
        let file = directory.appendingPathComponent("NYE.djrig")
        try source.exportPackage(to: file)
        let initial = target.active
        let report = try target.importPackage(from: file)
        XCTAssertEqual(report.document, doc)
        XCTAssertEqual(target.staged, doc)
        XCTAssertEqual(report.unresolvedEquipment, [slot])
        XCTAssertEqual(target.active, initial)
        try target.resolveEquipment([slot: "launchpad"])
        try target.promote()
        XCTAssertEqual(target.active.assets, doc.assets)
        XCTAssertEqual(target.active.bindings.first?.match, "launchpad")
        XCTAssertEqual(target.resolved.themes.first?.name, "gold")
    }

    func testRejectsNonJSONUnknownKeysAndNewerVersions() throws {
        XCTAssertThrowsError(try ShowArchive.decode(Data("name: yaml\nschema: x".utf8)))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: package(ShowDocument())) as? [String: Any])
        object["exec"] = "rm -rf /"
        XCTAssertThrowsError(try ShowArchive.decode(JSONSerialization.data(withJSONObject: object)))
        object["exec"] = nil
        object["version"] = ShowDocument.formatVersion + 1
        XCTAssertThrowsError(try ShowArchive.decode(JSONSerialization.data(withJSONObject: object))) {
            guard case .unsupported = $0 as? ShowError else { return XCTFail("\($0)") }
        }
    }

    func testAssetsAreBoundedAndNamedSafely() {
        let big = Data(repeating: 0x89, count: ShowLimits.assetBytes + 1).base64EncodedString()
        for asset in [
            ShowAsset(name: "../../etc/passwd", mime: "image/png", data: ShowImageFixture.png),
            ShowAsset(name: "a.png", mime: "image/png", data: big),
            ShowAsset(name: "a.png", mime: "audio/mpeg", data: ShowImageFixture.png),
            ShowAsset(name: "a.png", mime: "image/png", data: "!!!"),
            ShowAsset(name: "a.png", mime: "image/jpeg", data: ShowImageFixture.png)
        ] {
            XCTAssertFalse(ShowDocument(assets: [asset]).problems().isEmpty, asset.name)
        }
        let dangling = ShowDocument(visuals: [ShowVisual(name: "V", theme: nil, asset: "missing.png")])
        XCTAssertFalse(dangling.problems().isEmpty)
    }

    func testImportStagesOnlyAndPromotionNeedsEquipment() throws {
        let (shows, _) = makeShows()
        let before = shows.active
        let report = try shows.importPackage(data: package(device("pad")))
        XCTAssertEqual(report.unresolvedEquipment, ["pad"])
        XCTAssertEqual(shows.active, before)
        XCTAssertThrowsError(try shows.promote()) {
            XCTAssertEqual($0 as? ShowError, .unresolvedEquipment(["pad"]))
        }
        try shows.resolveEquipment(["pad": "launchpad"])
        XCTAssertEqual(shows.staged?.bindings.first?.match, "launchpad")
        XCTAssertEqual(shows.staged?.equipment.first?.id, "launchpad")
        XCTAssertTrue(shows.unresolvedEquipment.isEmpty)
        try shows.promote()
        XCTAssertEqual(shows.active.bindings.first?.match, "launchpad")
        XCTAssertNil(shows.staged)
    }

    func testKnownRolesDefaultToLogicalS8LaunchpadDaw() throws {
        let (shows, _) = makeShows()
        XCTAssertEqual(shows.knownEquipment, ["s8", "launchpad", "daw"])
        for role in ["s8", "launchpad", "daw"] {
            let report = try shows.importPackage(data: package(device(role)))
            XCTAssertTrue(report.unresolvedEquipment.isEmpty, role)
        }
    }

    func testImportRemapAppliedAndUnknownTargetRejected() throws {
        let (shows, _) = makeShows()
        let report = try shows.importPackage(data: package(device("pad")), equipment: ["pad": "daw"])
        XCTAssertTrue(report.unresolvedEquipment.isEmpty)
        XCTAssertEqual(shows.staged?.bindings.first?.match, "daw")
        for target in ["Launchpad_Mini", "bad name!"] {
            XCTAssertThrowsError(try shows.importPackage(data: package(device("pad")), equipment: ["pad": target]))
        }
        XCTAssertEqual(shows.staged?.bindings.first?.match, "daw", "failed import must not replace staging")
    }

    func testUnresolvedStagedShowNeverPromotesAcrossRestart() throws {
        let (shows, url) = makeShows()
        _ = try shows.importPackage(data: package(device("pad")))
        // Losing the sidecar must not make the staged show promotable.
        try? FileManager.default.removeItem(at: url.appendingPathComponent("staged-unresolved.json"))
        let reopened = RigShows(store: ShowArchiveStore(directory: url))
        XCTAssertEqual(reopened.unresolvedEquipment, ["pad"])
        XCTAssertThrowsError(try reopened.promote()) {
            XCTAssertEqual($0 as? ShowError, .unresolvedEquipment(["pad"]))
        }
        XCTAssertTrue(reopened.active.bindings.isEmpty)
    }

    func testBuiltInRolesNeedNoDeclarationButOtherSlotsDo() {
        let builtIn = ShowDocument(bindings: ["s8", "launchpad", "daw"].map {
            binding("binding-\($0)", control: "midi.1.note.64", match: $0)
        })
        XCTAssertEqual(builtIn.problems(), [])
        XCTAssertFalse(ShowDocument(bindings: [binding("b", match: "pad")]).problems().isEmpty)
    }

    func testPromoteReportsResolvedInheritedBindings() throws {
        let (shows, url) = makeShows()
        let base = ShowDocument(
            name: "Rig", bindings: [binding("a", match: "s8"), binding("b", control: "left.button.3")]
        )
        let venue = ShowDocument(
            name: "Venue", bindings: [binding("a", control: "left.button.5", match: "launchpad")], base: [base]
        )
        var received: ShowDocument?
        shows.onPromote = { received = $0 }
        _ = try shows.importPackage(data: package(venue))
        try shows.promote()
        XCTAssertEqual(received, venue.effective)
        XCTAssertEqual(shows.resolved, venue.effective)
        XCTAssertEqual(received?.bindings.map(\.match), ["launchpad", "*"])
        XCTAssertEqual(RigShows(store: ShowArchiveStore(directory: url)).resolved, venue.effective)
    }

    func testLockBlocksEveryMutationButNotExport() throws {
        let (shows, url) = makeShows()
        try shows.stage(bindings: [binding("b1")], macros: [], layout: nil)
        shows.isLocked = { true }
        let data = try package(ShowDocument())
        XCTAssertThrowsError(try shows.promote()) { XCTAssertEqual($0 as? ShowError, .locked) }
        XCTAssertThrowsError(try shows.stage(bindings: [], macros: [], layout: nil))
        XCTAssertThrowsError(try shows.importPackage(data: data))
        XCTAssertThrowsError(try shows.discardStaged())
        XCTAssertThrowsError(try shows.restore(revision: "000001"))
        XCTAssertNotNil(shows.staged)
        let out = url.appendingPathExtension("djrig")
        addTeardownBlock { try? FileManager.default.removeItem(at: out) }
        XCTAssertNoThrow(try shows.exportPackage(to: out))
    }

    func testPromoteSavesRevisionAndRestoreKeepsHistory() throws {
        let (shows, _) = makeShows()
        try shows.stage(bindings: [binding("b1")], macros: [], layout: nil)
        var promoted = 0
        shows.onPromote = { _ in promoted += 1 }
        try shows.promote(note: "first")
        XCTAssertEqual(promoted, 1)
        XCTAssertEqual(shows.revisions.count, 1)
        XCTAssertTrue(shows.revisions[0].note == "first")
        try shows.stage(bindings: [binding("b2", control: "left.button.3")], macros: [], layout: nil)
        try shows.promote()
        XCTAssertEqual(shows.revisions.count, 2)
        try shows.restore(revision: shows.revisions.last?.id ?? "")
        XCTAssertTrue(shows.active.bindings.isEmpty)
        XCTAssertEqual(shows.revisions.count, 3)
        XCTAssertThrowsError(try shows.restore(revision: "../live")) {
            XCTAssertEqual($0 as? ShowError, .missingRevision)
        }
    }

    func testStagedAndLiveSurviveRestartSeparately() throws {
        let (shows, url) = makeShows()
        try shows.stage(bindings: [binding("b1")], macros: [], layout: nil)
        try shows.promote()
        try shows.stage(bindings: [binding("b1"), binding("b2", control: "left.button.3")], macros: [], layout: nil)
        let reopened = RigShows(store: ShowArchiveStore(directory: url))
        XCTAssertEqual(reopened.active.bindings.count, 1)
        XCTAssertEqual(reopened.staged?.bindings.count, 2)
    }

    func testInvalidStageChangesNothing() throws {
        let (shows, _) = makeShows()
        try shows.stage(bindings: [binding("b1")], macros: [], layout: nil)
        let duplicate = [binding("x"), binding("y")]
        XCTAssertThrowsError(try shows.stage(bindings: duplicate, macros: [], layout: nil))
        XCTAssertEqual(shows.staged?.bindings.map(\.id), ["b1"])
    }

    func testInheritanceOverridesById() {
        let base = ShowDocument(name: "Rig", bindings: [binding("a"), binding("b", control: "left.button.3")])
        var venue = ShowDocument(name: "Venue", bindings: [binding("a", control: "left.button.5")], base: [base])
        XCTAssertEqual(venue.effective.bindings.map(\.control), ["left.button.5", "left.button.3"])
        venue.bindings.append(binding("c", control: "left.button.5"))
        XCTAssertFalse(venue.problems().isEmpty, "two ids claiming one control must fail")
    }
}
