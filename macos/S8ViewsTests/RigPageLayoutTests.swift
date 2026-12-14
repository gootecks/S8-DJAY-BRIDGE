import CoreGraphics
import Foundation
import S8Views
import XCTest

final class RigPageLayoutTests: XCTestCase {
    private func json(_ text: String) -> Data {
        Data(text.utf8)
    }

    private let validJSON = """
    {"schema":"rig-layout/1","name":"Mine",
     "layout":{"accent":"FFB832","main":{"x":4,"y":36,"width":472,"height":182},
               "footer":{"x":4,"y":222,"width":472,"height":46}},
     "requires":{"pages":["deck"],"widgets":["main","footer"],"hardware":["s8"]}}
    """

    func testStandardAndPresetsAreValidAndBelowTheStrip() {
        XCTAssertTrue(RigPageLayout.standard.isValid, "\(RigPageLayout.standard.problems)")
        for preset in RigPageLayout.presets {
            XCTAssertTrue(preset.layout.isValid, "\(preset.id): \(preset.layout.problems)")
            XCTAssertGreaterThanOrEqual(preset.layout.main.minY, 34)
            XCTAssertGreaterThanOrEqual(preset.layout.footer.minY, 34)
        }
        for theme in RigPageLayout.themes {
            XCTAssertTrue(RigPageLayout.standard.withAccent(theme.accent).isValid, theme.title)
        }
    }

    func testRejectsUnsafeGeometry() {
        let standard = RigPageLayout.standard
        let overlapping = standard.setting(.footer, to: CGRect(x: 4, y: 200, width: 472, height: 60))
        XCTAssertTrue(overlapping.problems.contains("Main and footer overlap."))
        let underStrip = standard.setting(.main, to: CGRect(x: 4, y: 20, width: 472, height: 150))
        XCTAssertFalse(underStrip.isValid)
        let offScreen = standard.setting(.footer, to: CGRect(x: 300, y: 222, width: 200, height: 46))
        XCTAssertFalse(offScreen.isValid)
        let tiny = standard.setting(.footer, to: CGRect(x: 4, y: 240, width: 472, height: 12))
        XCTAssertFalse(tiny.isValid)
        let fractional = standard.setting(.main, to: CGRect(x: 4.5, y: 36, width: 472, height: 182))
        XCTAssertFalse(fractional.isValid)
    }

    func testTouchingRegionsAreNotOverlap() {
        let layout = RigPageLayout(
            accent: "00A8FF", main: CGRect(x: 4, y: 36, width: 300, height: 232),
            footer: CGRect(x: 304, y: 36, width: 172, height: 232)
        )
        XCTAssertTrue(layout.isValid, "\(layout.problems)")
    }

    func testAccentMustBeSixHexAndReadable() {
        for bad in ["", "00A8F", "#00A8FF", "GGGGGG", "00A8FFFF", "000000", "101010"] {
            XCTAssertFalse(RigPageLayout.standard.withAccent(bad).isValid, bad)
        }
        XCTAssertTrue(RigPageLayout.standard.withAccent("ffb832").isValid)
    }

    func testReplacingClampsAndRefusesOverlap() throws {
        let wild = CGRect(x: -50, y: 600, width: 900, height: 5)
        let moved = try XCTUnwrap(RigPageLayout.standard.replacing(.footer, with: wild))
        XCTAssertEqual(moved.footer, CGRect(x: 4, y: 268 - 28, width: 472, height: 28))
        XCTAssertTrue(moved.isValid)
        XCTAssertNil(RigPageLayout.standard.replacing(.main, with: CGRect(x: 4, y: 36, width: 472, height: 200)))
    }

    func testExportImportRoundTripIsReadableAndStable() throws {
        let document = RigLayoutDocument(
            name: "Round trip", layout: .standard, surfaces: ["right": RigPageLayout.presets[1].layout]
        )
        let data = try document.exported()
        let text = try XCTUnwrap(String(bytes: data, encoding: .utf8))
        XCTAssertTrue(text.contains("\"x\" : 4"))
        for key in ["footerModule", "deckMode", "pageRules"] {
            XCTAssertFalse(text.contains("\"\(key)\""), "Legacy defaults need no \(key) field")
        }
        let imported = try RigLayoutDocument.imported(data)
        XCTAssertEqual(imported, document)
        XCTAssertEqual(imported.resolved(for: .left), .standard)
        XCTAssertEqual(imported.resolved(for: .right), RigPageLayout.presets[1].layout)
        XCTAssertEqual(try imported.exported(), data)
    }

    func testImportsValidFileWithDeclaredDependencies() throws {
        let document = try RigLayoutDocument.imported(json(validJSON))
        XCTAssertEqual(document.layout.accent, "FFB832")
        XCTAssertEqual(document.requires.hardware, ["s8"])
        XCTAssertEqual(document.layout.footerModule, .partner)
        XCTAssertEqual(document.layout.deckMode, .standard)
        XCTAssertEqual(document.pageRules, [:])
    }

    func testImportReportsEveryUnknownDependencyAndRejectsAll() {
        let text = validJSON.replacingOccurrences(
            of: "\"requires\":{",
            with: "\"requires\":{\"providers\":[\"cloud\"],\"actions\":[\"load\"],\"integrations\":[\"rekordbox\"],"
        ).replacingOccurrences(of: "\"pages\":[\"deck\"]", with: "\"pages\":[\"deck\",\"mixer\"]")
        XCTAssertThrowsError(try RigLayoutDocument.imported(json(text))) { error in
            let problems = (error as? RigLayoutImportError)?.problems ?? []
            for needle in ["page 'mixer'", "provider 'cloud'", "action 'load'", "integration 'rekordbox'"] {
                XCTAssertTrue(problems.contains { $0.contains(needle) }, "\(needle) in \(problems)")
            }
            XCTAssertEqual(problems.count, 4)
        }
    }

    func testImportRejectsUnknownKeysBadSchemaSurfacesAndBadGeometry() {
        let cases = [
            validJSON.replacingOccurrences(of: "\"name\"", with: "\"script\":\"x\",\"name\""),
            validJSON.replacingOccurrences(of: "\"height\":182", with: "\"height\":182,\"z\":1"),
            validJSON.replacingOccurrences(of: "rig-layout/1", with: "rig-layout/2"),
            validJSON.replacingOccurrences(of: "\"height\":182", with: "\"height\":400"),
            validJSON.replacingOccurrences(of: "\"requires\"", with: "\"surfaces\":{\"centre\":{}},\"requires\""),
            validJSON.replacingOccurrences(of: "\"name\":\"Mine\"", with: "\"name\":\"\""),
            "[1,2]", "not json", "{}"
        ]
        for text in cases {
            XCTAssertThrowsError(try RigLayoutDocument.imported(json(text)), text) { error in
                XCTAssertTrue(error is RigLayoutImportError)
            }
        }
    }

    func testSurfaceModulesModesAndRulesRoundTrip() throws {
        var left = RigPageLayout.standard
        left.footerModule = .status
        left.deckMode = .waveform
        var right = RigPageLayout.standard
        right.footerModule = .hidden
        let document = RigLayoutDocument(
            name: "Performance", layout: .standard, surfaces: ["left": left, "right": right],
            requires: RigLayoutRequirements(
                pages: ["deck", "coach"], widgets: ["partner-footer", "status-footer", "waveform"],
                providers: ["waveform-analysis"], actions: ["page-rule", "zoom-waveform"],
                hardware: ["s8"], integrations: ["djay"]
            ),
            pageRules: ["left": RigPageRule(idle: .coach, playing: .deck)]
        )
        let imported = try RigLayoutDocument.imported(document.exported())
        XCTAssertEqual(imported.resolved(for: .left), left)
        XCTAssertEqual(imported.resolved(for: .right), right)
        XCTAssertEqual(imported, document)
    }

    func testHiddenFooterFreesMainSpaceWithoutDiscardingFooterFrame() throws {
        var layout = RigPageLayout.standard
        let taller = CGRect(x: 4, y: 36, width: 472, height: 232)
        XCTAssertNil(layout.replacing(.main, with: taller))
        layout.footerModule = .hidden
        layout.deckMode = .waveform
        var resized = try XCTUnwrap(layout.replacing(.main, with: taller))
        XCTAssertTrue(resized.isValid, "\(resized.problems)")
        XCTAssertEqual(resized.main, taller)
        XCTAssertEqual(resized.footer, layout.footer)
        XCTAssertEqual(resized.deckMode, .waveform)
        let unsafe = resized.setting(.main, to: CGRect(x: 4, y: 20, width: 472, height: 232))
        XCTAssertFalse(unsafe.isValid)
        resized.footerModule = .status
        XCTAssertTrue(resized.problems.contains("Main and footer overlap."))
    }

    func testImportRejectsWrongModuleAndRuleTypes() {
        let edits = [
            "\"deckMode\":true", "\"deckMode\":\"video\"", "\"footerModule\":null", "\"footerModule\":[]"
        ]
        let rules = [
            "null", "[]", "{\"left\":null}", "{\"left\":{\"idle\":\"coach\"}}",
            "{\"left\":{\"idle\":0,\"playing\":\"deck\"}}"
        ]
        for edit in edits {
            let text = validJSON.replacingOccurrences(of: "\"accent\"", with: "\(edit),\"accent\"")
            XCTAssertThrowsError(try RigLayoutDocument.imported(json(text)), edit)
        }
        for rule in rules {
            let text = validJSON.replacingOccurrences(of: "\"requires\"", with: "\"pageRules\":\(rule),\"requires\"")
            XCTAssertThrowsError(try RigLayoutDocument.imported(json(text)), rule)
        }
    }

    func testImportAndExportRejectListRulesAndUnknownRuleSurfaces() throws {
        var document = try RigLayoutDocument.imported(json(validJSON))
        document.pageRules = [
            "left": RigPageRule(idle: .browser, playing: .requests),
            "middle": RigPageRule(idle: .coach, playing: .deck)
        ]
        XCTAssertThrowsError(try document.exported())
        XCTAssertThrowsError(try RigLayoutDocument.imported(JSONEncoder().encode(document))) { error in
            let problems = (error as? RigLayoutImportError)?.problems ?? []
            for term in ["(idle)", "(playing)", "'middle'"] {
                XCTAssertTrue(problems.contains { $0.contains(term) }, "\(term) in \(problems)")
            }
        }
    }

    func testImportRejectsUnknownFieldsInsideRulesAndVariants() {
        let text = validJSON.replacingOccurrences(
            of: "\"requires\"",
            with: """
            "pageRules":{"left":{"idle":"deck","playing":"coach","script":"x"}},
            "surfaces":{"right":{"shape":"pill"}},"requires"
            """
        )
        XCTAssertThrowsError(try RigLayoutDocument.imported(json(text))) { error in
            let problems = (error as? RigLayoutImportError)?.problems ?? []
            XCTAssertTrue(problems.contains("Unknown key 'pageRules.left.script'."))
            XCTAssertTrue(problems.contains("Unknown key 'surfaces.right.shape'."))
        }
    }

    func testStatusFooterFollowsTheTargetInsteadOfThePartner() {
        let playing = DeckSnapshot(deck: 3, title: "Track", elapsed: 10, duration: 100, playing: true)
        let paused = DeckSnapshot(deck: 3, title: "Track", elapsed: 10, duration: 100)
        let partner = DeckSnapshot(deck: 4, title: "Other track")
        func render(_ module: RigFooterModule, _ deck: DeckSnapshot) -> Bitmap {
            var layout = RigPageLayout.standard
            layout.footerModule = module
            return RigPageRenderer.render(RigPageInput(page: .browser, deck: deck, partner: partner, layout: layout))
        }
        let status = render(.status, playing)
        let compactPartner = render(.partner, playing)
        let hidden = render(.hidden, playing)
        XCTAssertNotEqual(status, render(.status, paused))
        XCTAssertEqual(compactPartner, render(.partner, paused))
        XCTAssertNotEqual(status, compactPartner)
        XCTAssertEqual(hidden.pixel(column: 450, row: 250), hidden.pixel(column: 478, row: 250))
        XCTAssertNotEqual(status.pixel(column: 450, row: 250), hidden.pixel(column: 450, row: 250))
    }

    func testBrowserLabelsTheTargetEvenWithoutAListOrFooter() {
        var layout = RigPageLayout.standard
        layout.footerModule = .hidden
        func render(_ page: RigPage, deck: Int) -> Bitmap {
            RigPageRenderer.render(RigPageInput(page: page, deck: DeckSnapshot(deck: deck), layout: layout))
        }
        XCTAssertNotEqual(render(.browser, deck: 3), render(.browser, deck: 4))
        XCTAssertEqual(render(.requests, deck: 3), render(.requests, deck: 4))
    }

    func testWaveformModeUsesPresentationOnlyOnDeckPage() {
        let deck = DeckSnapshot(deck: 3, title: "Track", elapsed: 10, duration: 100, playing: true)
        let waveform = RigWaveformPresentation(
            deck: deck, sessionID: nil, generation: nil, trackID: nil, cache: nil, zoom: 1
        )
        func render(_ page: RigPage, _ mode: RigDeckMode, _ presentation: RigWaveformPresentation?) -> Bitmap {
            var layout = RigPageLayout.standard
            layout.deckMode = mode
            var input = RigPageInput(page: page, deck: deck, layout: layout)
            input.waveform = presentation
            return RigPageRenderer.render(input)
        }
        let standard = render(.deck, .standard, nil)
        let detailed = render(.deck, .waveform, waveform)
        XCTAssertEqual(standard, render(.deck, .waveform, nil))
        XCTAssertEqual(standard, render(.deck, .standard, waveform))
        XCTAssertNotEqual(standard, detailed)
        XCTAssertEqual(standard.pixel(column: 22, row: 250), detailed.pixel(column: 22, row: 250))
        XCTAssertEqual(render(.coach, .waveform, nil), render(.coach, .waveform, waveform))
    }

    func testImportRejectsOversizeFile() {
        let padded = validJSON + String(repeating: " ", count: RigLayoutDocument.maximumBytes)
        XCTAssertThrowsError(try RigLayoutDocument.imported(json(padded)))
    }
}
