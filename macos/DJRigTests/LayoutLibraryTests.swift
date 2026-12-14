@testable import DJRig
import S8Views
import XCTest

final class LayoutLibraryTests: XCTestCase {
    func testNamedLayoutRoundTripKeepsBaseVariantsRulesAndRequirements() throws {
        let store = makeStore()
        let original = layout(named: "Late set")
        _ = try store.saveLayout(original)
        _ = try store.saveTheme(name: "Warm", accent: "ffb832")

        let reopened = try LayoutLibraryStore(url: store.url).load()
        let restored = try XCTUnwrap(reopened.layouts.first)
        XCTAssertEqual(restored, original)
        XCTAssertEqual(restored.resolved(for: .left).footerModule, .hidden)
        XCTAssertEqual(restored.resolved(for: .right).deckMode, .waveform)
        XCTAssertEqual(reopened.themes, [LayoutLibrary.Theme(name: "Warm", accent: "FFB832")])
    }

    func testPreviousLayoutSurvivesShelfReplacementAndCanBeSwappedBack() throws {
        let store = makeStore()
        let original = layout(named: "Late set")
        var replacement = original
        replacement.surfaces.removeValue(forKey: "right")
        replacement.pageRules.removeValue(forKey: "right")
        _ = try store.saveLayout(original)
        _ = try store.remember(original)
        _ = try store.saveLayout(replacement)

        let reopened = LayoutLibraryStore(url: store.url)
        let snapshot = try reopened.load()
        XCTAssertEqual(snapshot.layouts, [replacement])
        let rollback = try XCTUnwrap(snapshot.previous)
        XCTAssertEqual(rollback, original)

        // A rollback is itself a layout change: the document it replaces can be restored in turn.
        _ = try reopened.remember(replacement)
        XCTAssertEqual(try store.load().previous, replacement)
    }

    func testRejectedLayoutAndThemeLeaveSavedEntriesIntact() throws {
        let store = makeStore()
        let original = layout(named: "Late set")
        _ = try store.saveLayout(original)
        _ = try store.saveTheme(name: "Warm", accent: "FFB832")
        let saved = try Data(contentsOf: store.url)

        var rejected = original
        rejected.requires.providers.append("unknown-provider")
        XCTAssertThrowsError(try store.saveLayout(rejected)) {
            let problems = ($0 as? RigLayoutImportError)?.problems ?? []
            XCTAssertTrue(problems.contains { $0.contains("unknown-provider") })
        }
        XCTAssertThrowsError(try store.saveTheme(name: "Warm", accent: "000001"))
        XCTAssertThrowsError(try store.saveTheme(name: "\n", accent: "FFB832"))
        XCTAssertEqual(try Data(contentsOf: store.url), saved)
    }

    func testUnreadableShelfIsNotSilentlyOverwritten() throws {
        let store = makeStore()
        _ = try store.saveTheme(name: "Warm", accent: "FFB832")
        let unreadable = Data("{\"layouts\":false}".utf8)
        try unreadable.write(to: store.url, options: .atomic)

        XCTAssertThrowsError(try store.saveLayout(layout(named: "Late set")))
        XCTAssertEqual(try Data(contentsOf: store.url), unreadable)
    }

    func testSimulationHasOnlyInventedEvidenceAndNoWaveform() throws {
        var layout = RigPageLayout.standard
        layout.deckMode = .waveform
        let idlePartner = try XCTUnwrap(
            LayoutPreviewSimulation.empty.input(side: .left, page: .deck, layout: layout)
        )
        XCTAssertEqual(idlePartner.deck.deck, 1)
        XCTAssertNil(idlePartner.partner)
        XCTAssertNil(idlePartner.waveform)

        let nearEnd = try XCTUnwrap(
            LayoutPreviewSimulation.nearEnd.input(side: .right, page: .browser, layout: layout)
        )
        XCTAssertEqual(nearEnd.deck.deck, 2)
        XCTAssertEqual(nearEnd.partner?.deck, 1)
        XCTAssertEqual(nearEnd.partner?.remaining, 8)
        XCTAssertEqual(nearEnd.list?.source, "Simulation")
        XCTAssertEqual(nearEnd.list?.rows.map(\.id), ["simulation"])
    }

    private func makeStore() -> LayoutLibraryStore {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock {
            if FileManager.default.fileExists(atPath: directory.path) {
                try FileManager.default.removeItem(at: directory)
            }
        }
        return LayoutLibraryStore(url: directory.appendingPathComponent("Layout Shelf.json"))
    }

    private func layout(named name: String) -> RigLayoutDocument {
        var left = RigPageLayout.standard.withAccent("FFB832")
        left.footerModule = .hidden
        var right = RigPageLayout.standard.withAccent("20D0C0")
        right.deckMode = .waveform
        return RigLayoutDocument(
            name: name, layout: .standard, surfaces: ["left": left, "right": right],
            requires: RigLayoutRequirements(widgets: ["main", "footer"], providers: ["deck-state"]),
            pageRules: [
                "left": RigPageRule(idle: .coach, playing: .deck),
                "right": RigPageRule(idle: .deck, playing: .coach)
            ]
        )
    }
}
