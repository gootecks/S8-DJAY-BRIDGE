@testable import DJRig
import XCTest

final class AudienceArtSourceTests: XCTestCase {
    func testPublicCopy() {
        XCTAssertEqual(AudienceArtCopy.countdownText(59), "59")
        XCTAssertEqual(AudienceArtCopy.countdownText(60), "1:00")
        XCTAssertEqual(AudienceArtCopy.countdownText(3661), "1:01:01")
        XCTAssertEqual(AudienceArtCopy.countdownText(-4), "0")
        XCTAssertEqual(AudienceArtCopy.lines(for: .blackout), [])
        XCTAssertEqual(AudienceArtCopy.lines(for: .visual), [])
        XCTAssertEqual(AudienceArtCopy.lines(for: .celebration), ["2027", "HAPPY NEW YEAR"])
        XCTAssertEqual(AudienceArtCopy.lines(for: .nowPlaying(nil)), [])
        XCTAssertEqual(AudienceArtCopy.lines(for: .nowPlaying(PublicTrack(title: "  ", artist: "\n"))), [])
        XCTAssertEqual(
            AudienceArtCopy.lines(for: .nowPlaying(PublicTrack(title: " A\tB\n", artist: "Z"))),
            ["NOW PLAYING", "A B", "Z"]
        )
        XCTAssertEqual(AudienceArtCopy.sanitized(String(repeating: "x", count: 500)).count, 120)
    }

    /// The audience drawing code may only see public scene data: no private model, no other windows or
    /// displays, no network, no files, and no producer integration is named or implied.
    func testArtSourcesImportOnlyGraphicsAndTouchNoPrivateOrExternalSurfaces() throws {
        let directory = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("DJRig")
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasPrefix("AudienceArt") || $0 == "PublicCanvas.swift" }
        XCTAssertGreaterThanOrEqual(names.count, 8)
        let allowedImports: Set = ["CoreGraphics", "CoreText", "Foundation", "SwiftUI"]
        let forbidden = [
            "Syphon", "RigModel", "SessionState", "SessionMonitor", "RigSession", "LinkedLibrary", "UserDefaults",
            "AXUIElement", "URLSession", "NWConnection", "CGDisplayCreateImage", "CGWindowList", "ScreenCaptureKit",
            "NSScreen", "FileManager", "Process()", "NSWorkspace", "contentsOf", "CoreAudio", "CoreMIDI", "IOKit",
            "ProcessInfo"
        ]
        for name in names {
            let text = try String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8)
            for line in text.split(separator: "\n") where line.hasPrefix("import ") {
                let module = String(line.dropFirst("import ".count))
                XCTAssertTrue(allowedImports.contains(module), "\(name) imports \(module)")
            }
            for token in forbidden {
                XCTAssertFalse(text.contains(token), "\(name) mentions \(token)")
            }
        }
    }
}
