@testable import DJRig
import Foundation
import XCTest

final class S8SavedMappingTests: XCTestCase {
    func testSavedSelectionIsEndpointSpecificAndMustResolveToAnInstalledFile() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let music = root.appendingPathComponent("Music")
        let sandbox = root.appendingPathComponent("Container Music")
        try files.createDirectory(at: music, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }
        try files.createSymbolicLink(at: sandbox, withDestinationURL: music)
        let name = "Kontrol S8 Bridge r9.djayMidiMapping"
        let installed = music.appendingPathComponent(name)
        let evan = music.appendingPathComponent("Evan.djayMidiMapping")
        let other = root.appendingPathComponent(name)
        for url in [installed, evan, other] {
            try Data().write(to: url)
        }
        let candidates = [evan, installed]
        let settings = root.appendingPathComponent("settings.plist")
        let second = root.appendingPathComponent("second.plist")
        let endpoint = "Kontrol S8 MIDI Full.midiConfiguration"
        try PropertyListEncoder().encode([
            endpoint: sandbox.appendingPathComponent(name).path,
            "Traktor Kontrol S8 Input.midiConfiguration": evan.path
        ]).write(to: settings)
        XCTAssertEqual(S8SavedMapping.selection(in: candidates, preferences: [settings]), installed)
        try PropertyListEncoder().encode([endpoint: evan.path]).write(to: second)
        XCTAssertNil(S8SavedMapping.selection(in: candidates, preferences: [settings, second]))
        try PropertyListEncoder().encode([endpoint: other.path]).write(to: settings)
        XCTAssertNil(S8SavedMapping.selection(in: candidates, preferences: [settings]))
        try PropertyListEncoder().encode(["Traktor Kontrol S8 Input.midiConfiguration": evan.path]).write(to: settings)
        XCTAssertNil(S8SavedMapping.selection(in: candidates, preferences: [settings]))
    }
}
