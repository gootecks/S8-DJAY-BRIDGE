@testable import S8Agent
import XCTest

final class NIConfigurationTests: XCTestCase {
    private let support = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let right = "<pageSet1><button id=\"BtnPlayButtonRight\"/></pageSet1>"

    private func configuration(rightPage: String) throws -> NIConfiguration {
        let snapshot = NIConfiguration(support: support, owner: "DJRig")
        let manager = FileManager.default
        try manager.createDirectory(at: snapshot.source.deletingLastPathComponent(), withIntermediateDirectories: true)
        addTeardownBlock { [support] in try FileManager.default.removeItem(at: support) }
        let xml = """
        <ni-controller-midi-map><midi-map type="TraktorKontrolS8" name="Custom">
          <controls><button id="BtnFx1ButtonRight"/></controls>
          <pageSet1Section1><pageSet1><button id="BtnPlayButtonLeft"/></pageSet1></pageSet1Section1>
          <pageSet1Section3><current_index>0</current_index>\(rightPage)</pageSet1Section3>
        </midi-map></ni-controller-midi-map>
        """
        try Data(xml.utf8).write(to: snapshot.source)
        return snapshot
    }

    func testEmptyRightBankDespiteSurvivingFXIsNotSafeToUse() throws {
        let snapshot = try configuration(rightPage: "")
        XCTAssertThrowsError(try snapshot.begin())
        XCTAssertFalse(FileManager.default.fileExists(atPath: snapshot.pending.path))
    }

    func testChangedPagesBlockRecoveryAcrossRestartWithoutReplacingEitherVersion() throws {
        let snapshot = try configuration(rightPage: right)
        let original = try Data(contentsOf: snapshot.source)
        try snapshot.begin()
        let damaged = Data("<ni-controller-midi-map/>".utf8)
        try damaged.write(to: snapshot.source)
        XCTAssertThrowsError(try snapshot.verify())
        let restart = NIConfiguration(support: support, owner: "DJRig")
        XCTAssertThrowsError(try restart.finish())
        XCTAssertEqual(try Data(contentsOf: snapshot.source), damaged)
        XCTAssertEqual(try Data(contentsOf: restart.pending), original)
        try original.write(to: snapshot.source)
        try restart.finish()
        let backups = try FileManager.default.contentsOfDirectory(
            at: snapshot.directory, includingPropertiesForKeys: nil
        )
        XCTAssertEqual(backups.count, 1)
        let archive = try XCTUnwrap(backups.first)
        XCTAssertNotEqual(archive, snapshot.pending)
        XCTAssertEqual(try Data(contentsOf: archive), original)
        let attributes = try FileManager.default.attributesOfItem(atPath: archive.path)
        XCTAssertEqual(attributes[.posixPermissions] as? Int, 0o600)
    }

    func testMissingLiveFileIsNotMistakenForLegacyRecoveryWithoutSnapshot() throws {
        let snapshot = try configuration(rightPage: right)
        try snapshot.begin()
        try FileManager.default.removeItem(at: snapshot.source)
        XCTAssertThrowsError(try snapshot.finish())
        XCTAssertTrue(FileManager.default.fileExists(atPath: snapshot.pending.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: snapshot.source.path))
    }

    func testSecondAttemptCannotReplacePendingBackup() throws {
        let snapshot = try configuration(rightPage: right)
        let original = try Data(contentsOf: snapshot.source)
        try snapshot.begin()
        try (original + Data("\n".utf8)).write(to: snapshot.source)
        XCTAssertThrowsError(try snapshot.begin())
        XCTAssertEqual(try Data(contentsOf: snapshot.pending), original)
    }
}
