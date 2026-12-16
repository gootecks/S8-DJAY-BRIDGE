@testable import S8App
import XCTest

final class MappingInstallerTests: XCTestCase {
    func testNewestRevisionIsChosenNumerically() throws {
        let folder = TestFolder()
        defer { folder.remove() }
        let source = folder.folder("bundle")
        for name in ["Kontrol S8 Bridge r9", "Kontrol S8 Bridge r10", "Kontrol S8 Bridge Evan r5"] {
            let file = source.appendingPathComponent("\(name).djayMidiMapping")
            FileManager.default.createFile(atPath: file.path, contents: nil)
        }
        let installer = MappingInstaller(source: source, destination: folder.folder("djay"))
        XCTAssertEqual(try installer.mappingName(for: .standard), "Kontrol S8 Bridge r10")
        XCTAssertEqual(try installer.mappingName(for: .evan), "Kontrol S8 Bridge Evan r5")
    }

    @MainActor
    func testEvanUpgradeNeedsConsentAndKeepsTheEditedMapping() throws {
        let folder = TestFolder()
        defer { folder.remove() }
        let source = folder.folder("bundle")
        let djay = folder.folder("djay")
        let old = djay.appendingPathComponent("Kontrol S8 Bridge Evan r4.djayMidiMapping")
        let name = "Kontrol S8 Bridge Evan r5.djayMidiMapping"
        let current = djay.appendingPathComponent(name)
        try Data("edited".utf8).write(to: old)
        try Data("new".utf8).write(to: source.appendingPathComponent(name))
        let installer = MappingInstaller(source: source, destination: djay)
        let installed = try installer.installMissing(layout: .standard) { _ in
            XCTFail("Default should not prompt to move Evan")
            return false
        }
        XCTAssertTrue(installed.isEmpty)
        XCTAssertThrowsError(try installer.installMissing(layout: .evan) { _ in false })
        XCTAssertEqual(try Data(contentsOf: old), Data("edited".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: current.path))
        _ = try installer.installMissing(layout: .evan) { _ in true }
        let backup = folder.folder("Kontrol S8 Bridge old").appendingPathComponent(old.lastPathComponent)
        XCTAssertEqual(try Data(contentsOf: backup), Data("edited".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
        XCTAssertEqual(try Data(contentsOf: current), Data("new".utf8))
    }

    @MainActor
    func testInstallNeverOverwrites() throws {
        let folder = TestFolder()
        defer { folder.remove() }
        let source = folder.folder("bundle")
        let djay = folder.folder("djay")
        let name = "Kontrol S8 Bridge r9.djayMidiMapping"
        FileManager.default.createFile(atPath: source.appendingPathComponent(name).path, contents: Data("new".utf8))
        FileManager.default.createFile(atPath: djay.appendingPathComponent(name).path, contents: Data("edited".utf8))
        let installer = MappingInstaller(source: source, destination: djay)
        XCTAssertEqual(try installer.installMissing(), [])
        XCTAssertEqual(try Data(contentsOf: djay.appendingPathComponent(name)), Data("edited".utf8))
    }

    @MainActor
    func testMissingDjayFolderIsReported() {
        let folder = TestFolder()
        defer { folder.remove() }
        let missing = folder.url.appendingPathComponent("none")
        let installer = MappingInstaller(source: folder.folder("bundle"), destination: missing)
        XCTAssertThrowsError(try installer.installMissing()) { error in
            XCTAssertEqual(error as? MappingError, .djayFolderMissing(missing.path))
        }
    }
}
