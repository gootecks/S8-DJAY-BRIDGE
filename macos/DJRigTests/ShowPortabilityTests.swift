@testable import DJRig
import S8Views
import XCTest

enum ShowImageFixture {
    static let png = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVQI12P4f50BAASvAdcR8w9h"
        + "AAAAAElFTkSuQmCC"
    static let jpeg = "/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAMCAgICAgMCAgIDAwMDBAYEBAQEBAgGBgUGCQgKCgkI"
        + "CQkKDA8MCgsOCwkJDRENDg8QEBEQCgwSExIQEw8QEBD/wAALCAABAAEBAREA/8QAFAABAAAAAAAA"
        + "AAAAAAAAAAAACf/EABQQAQAAAAAAAAAAAAAAAAAAAAD/2gAIAQEAAD8AKp//2Q=="
}

final class ShowPortabilityTests: XCTestCase {
    private func root(_ fields: String) -> String {
        #"{"schema":"djrig-show/1","version":1,"name":"Test",\#(fields)}"#
    }

    private func assertInvalid(_ text: String, mentioning expected: String, line: UInt = #line) {
        XCTAssertThrowsError(try ShowArchive.decode(Data(text.utf8)), line: line) { error in
            guard case let .invalid(problems) = error as? ShowError else {
                return XCTFail("Unexpected error: \(error)", line: line)
            }
            XCTAssertTrue(problems.contains { $0.contains(expected) }, "\(problems)", line: line)
        }
    }

    func testRejectsUnknownKeysAtEveryNestedSchemaBoundary() {
        func macro(_ step: String, extra: String = "") -> String {
            #""macros":[{"id":"x","steps":[\#(step)]\#(extra)}]"#
        }
        let cases = [
            (#""bindings":[{"usbSerial":"123"}]"#, "bindings[0].usbSerial"),
            (macro(#"{"kind":"delay"}"#, extra: #", "endpoint":"example""#), "macros[0].endpoint"),
            (macro(#"{"kind":"delay","ticket":"private"}"#), "steps[0].ticket"),
            (macro(#"{"kind":"wait","condition":{"fact":"page","value":"deck","hostname":"test"}}"#),
             "condition.hostname"),
            (macro(#"{"kind":"branch","then":[{"kind":"delay","network":"private"}]}"#), "then[0].network"),
            (macro(#"{"kind":"branch","otherwise":[{"kind":"delay","secret":"private"}]}"#), "otherwise[0].secret"),
            (#""base":[{"machineID":"123"}]"#, "base[0].machineID"),
            (#""layout":{"layout":{"main":{"path":"/tmp/private"}}}"#, "layout.layout.main.path"),
            (#""layout":{"surfaces":{"left":{"footer":{"key":"private"}}}}"#, "layout.surfaces.left.footer.key"),
            (#""layout":{"requires":{"networks":["private"]}}"#, "layout.requires.networks"),
            (#""equipment":[{"endpoint":"private"}]"#, "equipment[0].endpoint"),
            (#""assets":[{"path":"private"}]"#, "assets[0].path")
        ]
        for (fields, path) in cases {
            assertInvalid(root(fields), mentioning: path)
        }
    }

    func testRejectsMalformedDepthAndAmbiguousKeysBeforeDecoding() {
        assertInvalid(#"{"other":"# + String(repeating: "[", count: 500), mentioning: "nested too deeply")
        assertInvalid(root(#""bindings":[],"bind\u0069ngs":[{"secret":"hidden"}]"#), mentioning: "duplicate keys")
        var nested = #"{"kind":"delay"}"#
        for _ in 0 ..< RigMacroLimits.maxNesting {
            nested = #"{"kind":"delay","otherwise":[\#(nested)]}"#
        }
        assertInvalid(root(#""macros":[{"id":"m","steps":[\#(nested)]}]"#), mentioning: "nested too deeply")
        var base = root(#""equipment":[]"#)
        for _ in 0 ..< (ShowDocument.maxDepth + 1) {
            base = root(#""base":[\#(base)]"#)
        }
        assertInvalid(base, mentioning: "Too many inherited records")
    }

    func testRejectsInvalidUTF8InObjectKeys() {
        let json = Data("{\"".utf8) + Data([0xFF]) + Data("\":0}".utf8)
        XCTAssertThrowsError(try ShowArchive.decode(json)) { error in
            XCTAssertEqual(error as? ShowError, .invalid(["Show files must use UTF-8 JSON."]))
        }
    }

    func testRoundTripsAtTheSupportedInheritanceAndBranchDepth() throws {
        let page = RigCondition(fact: .page, value: "deck")
        var step = RigMacroStep.delay(1)
        for _ in 1 ..< RigMacroLimits.maxNesting {
            step = .branch(page, then: [step])
        }
        var document = ShowDocument(name: "Countdown 12:34:56", macros: [RigMacro(id: "open", steps: [step])])
        for _ in 0 ..< ShowDocument.maxDepth {
            document = ShowDocument(base: [document])
        }
        XCTAssertEqual(try ShowArchive.decode(ShowArchive.encode(document)), document)
    }

    func testRejectsExportFileAliasesAndOverLimitReads() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let actual = folder.appendingPathComponent("show.djrig")
        let alias = folder.appendingPathComponent("alias.djrig")
        let package = try ShowArchive.encode(ShowDocument())
        try package.write(to: actual)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: actual)
        XCTAssertThrowsError(try ShowArchive.read(alias))
        XCTAssertThrowsError(try ShowArchive.read(actual, limit: package.count - 1, label: "Test show")) {
            XCTAssertEqual($0 as? ShowError, .tooLarge("Test show"))
        }
        XCTAssertEqual(try ShowArchive.read(actual, limit: package.count), package)
    }

    func testRejectsRecognizablePrivateValuesOnImportAndExport() throws {
        let localProfile = RigCondition(fact: .profile, value: "relay.local")
        let hardwareID = ShowEquipment(id: "1CA10004-571A-48F6-80AE-D3B2F43F151B", kind: "s8", label: "S8")
        let cases = [
            ShowDocument(name: "/Users/alex/Music"),
            ShowDocument(name: #"C:\Users\Alex\Music"#),
            ShowDocument(workspace: "Drop/Private/song.flac"),
            ShowDocument(layout: RigLayoutDocument(name: "wss://relay.local:8421", layout: .standard)),
            ShowDocument(visuals: [ShowVisual(name: "password=example123", theme: nil, asset: nil)]),
            ShowDocument(equipment: [ShowEquipment(id: "127.0.0.1", kind: "pads", label: "Guest Pads")]),
            ShowDocument(equipment: [ShowEquipment(id: "slot", kind: "pads", label: "00:1A:2B:3C:4D:5E")]),
            ShowDocument(equipment: [hardwareID]),
            ShowDocument(macros: [RigMacro(id: "m", steps: [.wait(localProfile)])])
        ]
        for document in cases {
            XCTAssertThrowsError(try ShowArchive.encode(document))
            XCTAssertThrowsError(try ShowArchive.decode(JSONEncoder().encode(document))) { error in
                XCTAssertTrue(error.localizedDescription.contains("private"))
            }
        }
    }

    func testRejectsPNGMetadataAndUnexpectedImageStreamBytes() throws {
        let png = try XCTUnwrap(Data(base64Encoded: ShowImageFixture.png))
        let text = try XCTUnwrap(Data(base64Encoded: "AAAAFHRFWHRBdXRob3IAUHJpdmF0ZSBMYWJlbO5DsPA="))
        let extraDeflate = try XCTUnwrap(Data(base64Encoded: "AAAAEUlEQVQI12P4f50BAASvAddleHRyYVVVrVc="))
        let shortDeflate = try XCTUnwrap(Data(base64Encoded: "AAAAC0lEQVR4nGNgYAAAAAMAAbitOmM="))
        let oversizedHeader = try XCTUnwrap(Data(base64Encoded: "AAAADUlIRFIAABABAAAAAQgCAAAAPoGXFQ=="))
        let header = png.prefix(33)
        let trailer = png.suffix(12)
        let images: [Data] = [
            png.prefix(8), png.dropLast(), png + png, png + Data("private".utf8),
            header + text + png.dropFirst(33),
            header + extraDeflate + trailer,
            header + shortDeflate + trailer,
            png.prefix(8) + oversizedHeader + png.dropFirst(33)
        ]
        for image in images {
            try assertInvalidImage(image, mime: "image/png")
        }
    }

    func testRejectsJPEGMetadataTruncationAndConcatenation() throws {
        let jpeg = try XCTUnwrap(Data(base64Encoded: ShowImageFixture.jpeg))
        let exif = Data([0xFF, 0xE1, 0, 22]) + Data("Exif\0\0MM".utf8)
            + Data([0, 42, 0, 0, 0, 8, 0, 0, 0, 0, 0, 0])
        let comment = Data([0xFF, 0xFE, 0, 9]) + Data("private".utf8)
        let images: [Data] = [
            jpeg.prefix(3), jpeg.dropLast(), jpeg + jpeg, jpeg + Data("private".utf8),
            jpeg.prefix(2) + exif + jpeg.dropFirst(2), jpeg.prefix(2) + comment + jpeg.dropFirst(2)
        ]
        for image in images {
            try assertInvalidImage(image, mime: "image/jpeg")
        }
    }

    private func assertInvalidImage(_ data: Data, mime: String) throws {
        let document = ShowDocument(assets: [ShowAsset(name: "media", mime: mime, data: data.base64EncodedString())])
        let rawPackage = try JSONEncoder().encode(document)
        XCTAssertThrowsError(try ShowArchive.decode(rawPackage)) { error in
            XCTAssertTrue(error.localizedDescription.contains("bounded PNG or JPEG"))
        }
    }
}
