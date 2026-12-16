@testable import DJRig
import S8Views
import XCTest

@MainActor
final class ShowModuleTests: XCTestCase {
    private func package() -> ShowDocument {
        let library = ShowDocument(
            name: "Club",
            themes: [ShowTheme(name: "sunset", accent: "#FFB832", background: "#261030")],
            modules: [
                ShowModule(id: "warm", theme: "sunset"),
                ShowModule(id: "detail", deckMode: .waveform, footer: .status,
                           requires: RigLayoutRequirements(providers: ["waveform-analysis"]))
            ]
        )
        var show = ShowDocument(name: "Evening", workspace: "main", base: [library])
        show.setModule("warm", on: .left, enabled: true)
        show.setModule("detail", on: .left, enabled: true)
        return show
    }

    func testRoundTripReuseAndInheritedSwitchesDoNotChangeRoutes() throws {
        let show = package()
        let encoded = try ShowArchive.encode(show)
        let decoded = try ShowArchive.decode(encoded)
        XCTAssertEqual(decoded, show)
        let rig = try OperatorRig()
        defer { rig.teardown() }
        let shows = rig.model.shows
        _ = try shows.importPackage(data: encoded)
        try shows.saveLayer(.venue, name: "Club")
        var other = try shows.composition([.venue: "Club"], name: "Afternoon")
        other.workspace = "Second"
        other.setModule("warm", on: .left, enabled: false)
        other.setModule("warm", on: .right, enabled: true)
        let resolved = try ShowArchive.decode(ShowArchive.encode(other)).effective
        var base = RigLayoutDocument(name: "Local", layout: .standard)
        base.pageRules["right"] = RigPageRule(idle: .coach, playing: .deck)
        let applied = resolved.presenting(base)
        XCTAssertEqual(applied.resolved(for: .left).accent, base.layout.accent)
        XCTAssertEqual(applied.resolved(for: .left).footerModule, .status)
        XCTAssertEqual(applied.resolved(for: .right).accent, "FFB832")
        XCTAssertEqual(applied.pageRules, base.pageRules)
        XCTAssertEqual(try applied.exported(), try base.exported())
        base.layout.showBackground = "261030"
        XCTAssertEqual(try applied.exported(), try base.exported())
        XCTAssertEqual(resolved.workspace, "Second")
    }

    func testLegacyShowsAndInvalidDeclarations() throws {
        let legacy = Data(#"{"schema":"djrig-show/1","version":1,"name":"Old"}"#.utf8)
        XCTAssertEqual(try ShowArchive.decode(legacy), ShowDocument(name: "Old"))
        let prefix = #"{"schema":"djrig-show/1","version":1,"name":"Bad","#
        for field in [
            #""modules":null"#, #""modules":[{"id":"blank"}]"#,
            #""modules":[{"id":"m","footer":"status","exec":"script"}]"#,
            #""modules":[{"id":"m","footer":"status","theme":null}]"#,
            #""modules":[{"id":"m","footer":"hidden","requires":{"exec":"script"}}]"#,
            #""modules":[{"id":"m","footer":"hidden","requires":{"providers":["remote"]}}]"#,
            #""modules":[{"id":"m","footer":"hidden"},{"id":"m","footer":"status"}]"#,
            #""modules":[{"id":"m","theme":"unknown"}]"#,
            #""modules":[{"id":"localhost","footer":"status"}]"#,
            #""placements":[{"module":"unknown","side":"left","enabled":false}]"#,
            #""placements":[{"module":"m","side":"all","enabled":true}]"#
        ] {
            let json = prefix + field + "}"
            XCTAssertThrowsError(try ShowArchive.decode(Data(json.utf8)), field)
        }
        var invalid = package()
        invalid.placements.append(invalid.placements[0])
        XCTAssertThrowsError(try ShowArchive.encode(invalid))
        invalid = package()
        invalid.base[0].themes[0].background = "#FFFFFF"
        XCTAssertThrowsError(try ShowArchive.encode(invalid))
        invalid = package()
        invalid.modules = (0 ... ShowLimits.modules).map { ShowModule(id: "footer-\($0)", footer: .hidden) }
        XCTAssertThrowsError(try ShowArchive.encode(invalid))
    }

    func testLocalEditsKeepModulesAndRestoreReturnsToUnstyledDeckC() throws {
        let rig = try OperatorRig()
        defer { rig.teardown() }
        let model = rig.model
        let workspace = model.workspace
        let shows = model.shows
        workspace.handle("S8_RIG deck left 3")
        let decks = [3: DeckSnapshot(deck: 3, title: "Without analysis", elapsed: 32, duration: 100)]
        try shows.stageComposition(package())
        try shows.promote()
        let local = RigLayoutDocument(name: "Local", layout: RigPageLayout.standard.withAccent("3DDC84"))
        model.setLayoutDocument(local)
        let input = workspace.input(.left, decks: decks)
        XCTAssertEqual(input.deck.deck, 3)
        XCTAssertEqual(input.layout.deckMode, .waveform)
        XCTAssertEqual(input.layout.accent, "FFB832")
        var standard = input.layout
        standard.deckMode = .standard
        let fallback = workspace.input(.left, decks: decks, layout: standard)
        let expected = try capture((fallback, workspace.input(.right, decks: decks)))
        XCTAssertEqual(try captureWorkspace(workspace, decks: decks)[.left]?.bytes, expected[.left]?.bytes)
        try shows.restore(revision: XCTUnwrap(shows.revisions.first?.id))
        XCTAssertEqual(workspace.input(.left, decks: decks).layout, local.layout)
        XCTAssertEqual(workspace.deck(.left), 3)
    }

    func testStagingAndPromotionMatchPreviewWithMissingAnalysisAndRevert() throws {
        let rig = try OperatorRig()
        defer { rig.teardown() }
        let workspace = rig.model.workspace
        let shows = rig.model.shows
        let show = package()
        let layout = show.effective.presenting(workspace.layoutDocument)
        let preview = try XCTUnwrap(LayoutPreviewSimulation.playing.input(
            side: .left, page: .deck, layout: layout.resolved(for: .left)
        ))
        let decks = try [1: preview.deck, 3: XCTUnwrap(preview.partner)]
        let before = try captureWorkspace(workspace, decks: decks)
        let report = try shows.importPackage(data: ShowArchive.encode(show))
        XCTAssertEqual(try captureWorkspace(workspace, decks: decks)[.left]?.bytes, before[.left]?.bytes)
        try shows.promote()
        let after = try captureWorkspace(workspace, decks: decks)
        let expected = try capture((preview, workspace.input(.right, decks: decks)))
        XCTAssertEqual(after[.left]?.bytes, expected[.left]?.bytes)
        XCTAssertNotEqual(after[.left]?.bytes, before[.left]?.bytes)
        XCTAssertEqual(after[.right]?.bytes, before[.right]?.bytes)
        XCTAssertEqual(workspace.input(.left, decks: decks).layout.showBackground, "261030")
        XCTAssertEqual(workspace.browseRoute, .none)
        XCTAssertNil(rig.defaults.data(forKey: RigWorkspace.documentKey))
        var plain = report.document
        plain.base[0].modules[1].deckMode = .standard
        try shows.stageComposition(plain)
        try shows.promote()
        XCTAssertEqual(try captureWorkspace(workspace, decks: decks)[.left]?.bytes, after[.left]?.bytes)
        plain.setModule("detail", on: .left, enabled: false)
        plain.setModule("warm", on: .left, enabled: false)
        try shows.stageComposition(plain)
        try shows.promote()
        XCTAssertEqual(try captureWorkspace(workspace, decks: decks)[.left]?.bytes, before[.left]?.bytes)
        try save(before[.left], named: "before")
        try save(after[.left], named: "after")
        try save(after[.right], named: "right-unchanged")
    }

    private func save(_ record: CapturedRecord?, named name: String) throws {
        guard let path = ProcessInfo.processInfo.environment["RIG_MODULE_CAPTURE"], !path.isEmpty else { return }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let bitmap = try XCTUnwrap(record?.bitmap)
        XCTAssertTrue(bitmap.writePNG(to: directory.appendingPathComponent("\(name).png")))
    }
}
