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
        XCTAssertTrue(try XCTUnwrap(String(bytes: data, encoding: .utf8)).contains("\"x\" : 4"))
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

    func testImportRejectsOversizeFile() {
        let padded = validJSON + String(repeating: " ", count: RigLayoutDocument.maximumBytes)
        XCTAssertThrowsError(try RigLayoutDocument.imported(json(padded)))
    }
}
