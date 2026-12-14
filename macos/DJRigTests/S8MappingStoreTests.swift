import Darwin
@testable import DJRig
import Foundation
import XCTest

final class S8MappingStoreTests: XCTestCase {
    private let safe = S8MappingSaveState(locked: false, idle: true, djayRunning: false)
    private let newAction = "turntable2.gotoZero"

    func testChangesOnlySelectedDuplicateAddressAndKeepsExactBackup() throws {
        let store = try makeStore()
        var selected = control("turntable1.playPause", modifier: true)
        selected["output"] = ["midiMinValue": 3, "midiMaxValue": 99]
        selected["customMetadata"] = Data([1, 2, 3])
        let other = control("turntable1.playPause", modifier: true)
        let rawControls: [Any] = ["unrecognized future row", other, selected]
        var original = plist(controls: rawControls)
        original["outputs"] = [["keyPath": "turntable1.playing", "midiMaxValue": 127]]
        original["userInfo"] = ["padColorsActive": [1, 2, 3]]
        original["vendorExtension"] = ["revision": "X", "enabled": true] as [String: Any]
        let target = try write(original, named: "Target", in: store.mappingDirectory, format: .binary)
        let source = try write(plist(controls: [control(newAction)]), named: "Source", in: store.mappingDirectory)
        let before = try Data(contentsOf: target)
        let sourceBefore = try Data(contentsOf: source)
        let (mapping, catalog) = try load(target, from: store)
        let row = try XCTUnwrap(mapping.document.inputs.first { $0.id == 2 })
        XCTAssertEqual(row.address, "Ch 2 · Note 23 · djay modifier")
        XCTAssertTrue(row.matches(["ch", "note", "23", "modifier", "playPause"]))

        let backup = try store.save(mapping, input: row.id, action: newAction, catalog: catalog) { safe }
        XCTAssertEqual(backup.deletingLastPathComponent().path, store.backupDirectory.path)
        XCTAssertEqual(try Data(contentsOf: backup), before)
        XCTAssertEqual(try Data(contentsOf: source), sourceBefore)
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: store.mappingDirectory.path).sorted(),
            [source.lastPathComponent, target.lastPathComponent].sorted()
        )

        selected["keyPath"] = newAction
        original["controls"] = ["unrecognized future row", other, selected] as [Any]
        var format = PropertyListSerialization.PropertyListFormat.xml
        let result = try PropertyListSerialization.propertyList(from: Data(contentsOf: target), format: &format)
        XCTAssertEqual(format, .binary)
        XCTAssertEqual(result as? NSDictionary, original as NSDictionary)
    }

    func testOffersOnlyObservedCompatibleActionsAndFiltersWrongEndpoint() throws {
        let store = try makeStore()
        let start = "turntable1.fxToggle"
        var targetControl = control(start, message: 3, controlType: "rotary-64")
        targetControl["actionParameter"] = ["slot": 2]
        targetControl["condition"] = ["enabled": true]
        let target = try write(plist(controls: [targetControl]), named: "Target", in: store.mappingDirectory)
        let observations = observedActions(for: targetControl)
        _ = try write(plist(controls: observations), named: "Observed", in: store.mappingDirectory)
        var foreign = targetControl
        foreign["keyPath"] = "turntable1.bpmSync"
        let wrongEndpoint = try write(
            plist(controls: [foreign], endpoint: "Traktor Kontrol S8"), named: "NI", in: store.mappingDirectory
        )
        XCTAssertThrowsError(try S8MappingDocument(data: Data(contentsOf: wrongEndpoint))) {
            XCTAssertEqual($0 as? S8MappingError, .wrongEndpoint)
        }
        XCTAssertEqual(try store.installedMappings().map(\.id), ["Observed.djayMidiMapping", "Target.djayMidiMapping"])
        let (mapping, catalog) = try load(target, from: store)
        let row = try XCTUnwrap(mapping.document.inputs.first)
        XCTAssertTrue(row.matches(["no djay modifier", "cc", "fxtoggle"]))
        XCTAssertFalse(row.matches(["Note"]))
        XCTAssertEqual(catalog.alternatives(for: row), [newAction])
        XCTAssertThrowsError(
            try store.save(mapping, input: row.id, action: "turntable1.bpmSync", catalog: catalog) { safe }
        ) {
            XCTAssertEqual($0 as? S8MappingError, .incompatibleAction)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.backupDirectory.path))
    }

    func testDoesNotSaveWhileLockedBusyOrDjayRunning() throws {
        let store = try makeStore()
        let target = try writeEditable(in: store)
        let (mapping, catalog) = try load(target, from: store)
        let before = try Data(contentsOf: target)
        let unavailable: [(S8MappingSaveState, S8MappingError)] = [
            (.init(locked: true, idle: true, djayRunning: false), .locked),
            (.init(locked: false, idle: false, djayRunning: false), .busy),
            (.init(locked: false, idle: true, djayRunning: true), .djayRunning)
        ]
        for (state, error) in unavailable {
            XCTAssertThrowsError(try store.save(mapping, input: 0, action: newAction, catalog: catalog) { state }) {
                XCTAssertEqual($0 as? S8MappingError, error)
            }
        }
        XCTAssertEqual(try Data(contentsOf: target), before)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.backupDirectory.path))
    }

    func testDetectsDjayLaunchingBetweenApprovalAndReplacement() throws {
        let store = try makeStore()
        let target = try writeEditable(in: store)
        let (mapping, catalog) = try load(target, from: store)
        let before = try Data(contentsOf: target)
        var firstCheck = true
        XCTAssertThrowsError(try store.save(mapping, input: 0, action: newAction, catalog: catalog) {
            defer { firstCheck = false }
            return S8MappingSaveState(locked: false, idle: true, djayRunning: !firstCheck)
        }) {
            XCTAssertEqual($0 as? S8MappingError, .djayRunning)
        }
        XCTAssertEqual(try Data(contentsOf: target), before)
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: store.mappingDirectory.path), [target.lastPathComponent]
        )
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: store.backupDirectory.path), [])
    }

    func testDoesNotOverwriteNewDiskContentEvenAfterStaging() throws {
        let store = try makeStore()
        let target = try writeEditable(in: store)
        let (mapping, catalog) = try load(target, from: store)
        let external = try PropertyListSerialization.data(
            fromPropertyList: plist(controls: [control("turntable4.playPause")]), format: .xml, options: 0
        )
        var firstCheck = true
        XCTAssertThrowsError(try store.save(mapping, input: 0, action: newAction, catalog: catalog) {
            defer { firstCheck = false }
            if !firstCheck {
                do {
                    try external.write(to: target, options: .atomic)
                } catch {
                    XCTFail("Could not write the external edit: \(error)")
                }
            }
            return safe
        }) {
            XCTAssertEqual($0 as? S8MappingError, .stale)
        }
        XCTAssertEqual(try Data(contentsOf: target), external)
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: store.mappingDirectory.path), [target.lastPathComponent]
        )
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: store.backupDirectory.path), [])
    }

    func testRejectsByteIdenticalReplacementOfTheSelectedFile() throws {
        let store = try makeStore()
        let target = try writeEditable(in: store)
        let (mapping, catalog) = try load(target, from: store)
        let original = try Data(contentsOf: target)
        let replacement = target.appendingPathExtension("replacement")
        try original.write(to: replacement)
        try FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: replacement, to: target)
        XCTAssertThrowsError(try store.save(mapping, input: 0, action: newAction, catalog: catalog) { safe }) {
            XCTAssertEqual($0 as? S8MappingError, .stale)
        }
        XCTAssertEqual(try Data(contentsOf: target), original)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.backupDirectory.path))
    }

    func testRejectsForeignPathsAndSymlinkSwaps() throws {
        let store = try makeStore()
        let target = try writeEditable(in: store)
        let (mapping, catalog) = try load(target, from: store)
        let foreignStore = try makeStore()
        let foreign = try writeEditable(in: foreignStore)
        let foreignOriginal = try Data(contentsOf: foreign)
        let (foreignMapping, _) = try load(foreign, from: foreignStore)
        XCTAssertThrowsError(try store.save(foreignMapping, input: 0, action: newAction, catalog: catalog) { safe }) {
            XCTAssertEqual($0 as? S8MappingError, .unsafePath)
        }

        let files = FileManager.default
        try files.removeItem(at: target)
        try files.createSymbolicLink(at: target, withDestinationURL: foreign)
        XCTAssertTrue(try store.installedMappings().isEmpty)
        XCTAssertThrowsError(try store.save(mapping, input: 0, action: newAction, catalog: catalog) { safe }) {
            XCTAssertEqual($0 as? S8MappingError, .stale)
        }
        try files.removeItem(at: store.mappingDirectory)
        try files.createSymbolicLink(at: store.mappingDirectory, withDestinationURL: foreignStore.mappingDirectory)
        XCTAssertThrowsError(try store.installedMappings()) {
            XCTAssertEqual($0 as? S8MappingError, .unsafePath)
        }
        XCTAssertEqual(try Data(contentsOf: foreign), foreignOriginal)
        XCTAssertFalse(files.fileExists(atPath: store.backupDirectory.path))
    }

    private func observedActions(for control: [String: Any]) -> [[String: Any]] {
        let variants: [(String, [String: Any])] = [
            (newAction, [:]),
            ("turntable2.fxToggle", ["condition": ["enabled": false]]),
            ("turntable3.fxToggle", ["actionParameter": ["slot": 3]]),
            ("turntable4.fxToggle", ["controlType": "rotary-absolute"]),
            ("turntable2", [:]),
            ("turntable2.cue", ["midiMessageType": 1])
        ]
        return variants.map { key, fields in
            var result = control.merging(fields) { _, new in new }
            result["keyPath"] = key
            return result
        }
    }

    private func makeStore() throws -> S8MappingStore {
        let files = FileManager.default
        let temporary = files.temporaryDirectory
        // Use Darwin's physical path: /var and /tmp may themselves be symlinks on macOS.
        let resolved = try XCTUnwrap(realpath(temporary.path, nil))
        defer { free(resolved) }
        let root = URL(fileURLWithPath: String(cString: resolved), isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let mappings = root.appendingPathComponent("MIDI Mappings", isDirectory: true)
        try files.createDirectory(at: mappings, withIntermediateDirectories: true)
        addTeardownBlock { try? files.removeItem(at: root) }
        return S8MappingStore(
            mappingDirectory: mappings, backupDirectory: root.appendingPathComponent("Backups", isDirectory: true)
        )
    }

    private func control(
        _ action: String, message: Int = 1, modifier: Bool = false, controlType: String? = nil
    ) -> [String: Any] {
        var control: [String: Any] = ["keyPath": action, "midiChannel": 1, "midiData": 23, "midiMessageType": message]
        if modifier {
            control["modifier"] = true
        }
        if let controlType {
            control["controlType"] = controlType
        }
        return control
    }

    private func plist(controls: [Any], endpoint: String = S8MappingDocument.endpoint) -> [String: Any] {
        ["endpointName": endpoint, "schemeVersion": 1, "controls": controls, "uuid": "test-mapping"]
    }

    private func write(
        _ plist: [String: Any], named name: String, in directory: URL,
        format: PropertyListSerialization.PropertyListFormat = .xml
    ) throws -> URL {
        let url = directory.appendingPathComponent(name).appendingPathExtension(S8MappingDocument.fileExtension)
        try PropertyListSerialization.data(fromPropertyList: plist, format: format, options: 0).write(to: url)
        return url
    }

    private func writeEditable(in store: S8MappingStore) throws -> URL {
        try write(
            plist(controls: [control("turntable1.playPause"), control(newAction)]),
            named: "Mapping", in: store.mappingDirectory
        )
    }

    private func load(_ target: URL, from store: S8MappingStore) throws -> (S8InstalledMapping, S8MappingActions) {
        let installed = try store.installedMappings()
        let target = try XCTUnwrap(installed.first { $0.url == target })
        return (target, S8MappingActions(documents: installed.map(\.document)))
    }
}

extension S8MappingStoreTests {
    func testRefusesReplacementWhenBackupPathIsBlocked() throws {
        let store = try makeStore()
        let target = try writeEditable(in: store)
        let (mapping, catalog) = try load(target, from: store)
        let original = try Data(contentsOf: target)
        let blocker = Data("existing file".utf8)
        try blocker.write(to: store.backupDirectory)

        XCTAssertThrowsError(try store.save(mapping, input: 0, action: newAction, catalog: catalog) { safe }) {
            XCTAssertEqual($0 as? S8MappingError, .unsafePath)
        }
        XCTAssertEqual(try Data(contentsOf: target), original)
        XCTAssertEqual(try Data(contentsOf: store.backupDirectory), blocker)
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: store.mappingDirectory.path), [target.lastPathComponent]
        )
    }

    func testRealR9CopyReopensWithOnlyTheSelectedRowChanged() throws {
        let store = try makeStore()
        let fileManager = FileManager.default
        let frozen = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/s8/mappings/Kontrol S8 Bridge r9 2026-11-20.djayMidiMapping")
        let target = store.mappingDirectory.appendingPathComponent("Disposable r9.djayMidiMapping")
        try fileManager.copyItem(at: frozen, to: target)
        try fileManager.setAttributes([.posixPermissions: 0o640], ofItemAtPath: target.path)
        let original = try Data(contentsOf: target)
        let (mapping, catalog) = try load(target, from: store)
        let row = try XCTUnwrap(mapping.document.inputs.first {
            $0.action == "turntable1.playPause" && $0.address == "Ch 1 · Note 0 · No djay modifier"
        })
        let replacement = "turntable1.gotoZero"
        let backup = try store.save(mapping, input: row.id, action: replacement, catalog: catalog) { safe }

        let (reopened, _) = try load(target, from: store)
        let savedRow = try XCTUnwrap(reopened.document.inputs.first { $0.id == row.id })
        XCTAssertEqual(savedRow.address, row.address)
        XCTAssertEqual(savedRow.action, replacement)
        var format = PropertyListSerialization.PropertyListFormat.binary
        let result = try PropertyListSerialization.propertyList(from: Data(contentsOf: target), format: &format)
        XCTAssertEqual(format, .xml)
        let plist = try PropertyListSerialization.propertyList(from: original, format: nil)
        var expected = try XCTUnwrap(plist as? [String: Any])
        var controls = try XCTUnwrap(expected["controls"] as? [[String: Any]])
        controls[row.id]["keyPath"] = replacement
        expected["controls"] = controls
        XCTAssertEqual(result as? NSDictionary, expected as NSDictionary)
        XCTAssertEqual(try Data(contentsOf: backup), original)
        XCTAssertEqual(try Data(contentsOf: frozen), original)
        let targetMode = try fileManager.attributesOfItem(atPath: target.path)[.posixPermissions] as? Int
        let backupMode = try fileManager.attributesOfItem(atPath: backup.path)[.posixPermissions] as? Int
        XCTAssertEqual(targetMode, 0o640)
        XCTAssertEqual(backupMode, 0o600)
    }

    func testRejectsDirectoryReplacementAfterStagingDespiteIdenticalTarget() throws {
        let store = try makeStore()
        let target = try writeEditable(in: store)
        let (mapping, catalog) = try load(target, from: store)
        let original = try Data(contentsOf: target)
        let files = FileManager.default
        let renamed = store.mappingDirectory.deletingLastPathComponent().appendingPathComponent("Renamed")
        var firstCheck = true
        XCTAssertThrowsError(try store.save(mapping, input: 0, action: newAction, catalog: catalog) {
            defer { firstCheck = false }
            if !firstCheck {
                do {
                    try files.moveItem(at: store.mappingDirectory, to: renamed)
                    try files.createDirectory(at: store.mappingDirectory, withIntermediateDirectories: false)
                    try original.write(to: target)
                } catch {
                    XCTFail("Could not replace the directory: \(error)")
                }
            }
            return safe
        }) {
            XCTAssertEqual($0 as? S8MappingError, .stale)
        }
        for directory in [store.mappingDirectory, renamed] {
            XCTAssertEqual(try files.contentsOfDirectory(atPath: directory.path), [target.lastPathComponent])
            XCTAssertEqual(try Data(contentsOf: directory.appendingPathComponent(target.lastPathComponent)), original)
        }
        XCTAssertEqual(try files.contentsOfDirectory(atPath: store.backupDirectory.path), [])
    }
}
