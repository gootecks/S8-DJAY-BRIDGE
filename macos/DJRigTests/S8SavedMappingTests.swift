import Darwin
@testable import DJRig
import Foundation
import XCTest

final class S8SavedMappingTests: XCTestCase {
    func testSavedSelectionIsEndpointSpecificAndMustResolveToAnInstalledFile() throws {
        let files = FileManager.default
        let resolved = try XCTUnwrap(realpath(files.temporaryDirectory.path, nil))
        defer { free(resolved) }
        let root = URL(fileURLWithPath: String(cString: resolved), isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let music = root.appendingPathComponent("Music")
        let sandbox = root.appendingPathComponent("Container Music")
        try files.createDirectory(at: music, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }
        try files.createSymbolicLink(at: sandbox, withDestinationURL: music)
        let name = "Kontrol S8 Bridge r9.djayMidiMapping"
        let installed = music.appendingPathComponent(name)
        let evan = music.appendingPathComponent("Evan.djayMidiMapping")
        let other = root.appendingPathComponent(name)
        let mapping = [
            "endpointName": S8MappingDocument.endpoint,
            "controls": [["keyPath": "turntable1.playPause", "midiChannel": 0, "midiMessageType": 1, "midiData": 0]]
        ] as [String: Any]
        let mappingData = try PropertyListSerialization.data(fromPropertyList: mapping, format: .xml, options: 0)
        for url in [installed, evan, other] {
            try mappingData.write(to: url)
        }
        let store = S8MappingStore(
            mappingDirectory: music, backupDirectory: root.appendingPathComponent("Backups", isDirectory: true)
        )
        let candidates = try store.installedMappings().map(\.url)
        let settings = root.appendingPathComponent("settings.plist")
        let second = root.appendingPathComponent("second.plist")
        let endpoint = "Kontrol S8 MIDI Full.midiConfiguration"
        try PropertyListEncoder().encode([
            endpoint: sandbox.appendingPathComponent(name).path,
            "Traktor Kontrol S8 Input.midiConfiguration": evan.path
        ]).write(to: settings)
        let savedPreference = try Data(contentsOf: settings)
        try Data([0]).write(to: second)
        XCTAssertEqual(S8SavedMapping.selection(in: candidates, preferences: [second, settings]), installed)
        try PropertyListEncoder().encode([endpoint: evan.path]).write(to: second)
        XCTAssertNil(S8SavedMapping.selection(in: candidates, preferences: [settings, second]))
        XCTAssertEqual(S8SavedMapping.selection(in: candidates, preferences: [settings]), installed)
        XCTAssertEqual(S8SavedMapping.selection(in: candidates, preferences: [second]), evan)
        XCTAssertEqual(try Data(contentsOf: settings), savedPreference)
        try PropertyListEncoder().encode([endpoint: other.path]).write(to: settings)
        XCTAssertNil(S8SavedMapping.selection(in: candidates, preferences: [settings]))
        try PropertyListEncoder().encode(["Traktor Kontrol S8 Input.midiConfiguration": evan.path]).write(to: settings)
        XCTAssertNil(S8SavedMapping.selection(in: candidates, preferences: [settings]))
    }
}
