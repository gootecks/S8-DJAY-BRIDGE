@testable import S8Agent
import XCTest

final class NIConfigurationTests: XCTestCase {
    private let support = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let right = "<pageSet1><button id=\"BtnPlayButtonRight\"/></pageSet1>"

    private func configuration(_ data: Data) throws -> NIConfiguration {
        let snapshot = NIConfiguration(support: support, owner: "DJRig")
        let manager = FileManager.default
        try manager.createDirectory(at: snapshot.source.deletingLastPathComponent(), withIntermediateDirectories: true)
        addTeardownBlock { [support] in try FileManager.default.removeItem(at: support) }
        try data.write(to: snapshot.source)
        return snapshot
    }

    private func configuration(rightPage: String) throws -> NIConfiguration {
        let xml = """
        <ni-controller-midi-map><midi-map type="TraktorKontrolS8" name="Custom">
          <controls><button id="BtnFx1ButtonRight"/></controls>
          <pageSet1Section1><pageSet1><button id="BtnPlayButtonLeft"/></pageSet1></pageSet1Section1>
          <pageSet1Section3><current_index>0</current_index>\(rightPage)</pageSet1Section3>
        </midi-map></ni-controller-midi-map>
        """
        return try configuration(Data(xml.utf8))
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

    private func deckConfiguration(index: Int, cue: Int, last: Int = 0) -> Data {
        func pages(_ decks: [String]) -> String {
            decks.map { deck in
                """
                <pageSet1 name="Deck \(deck) - Basic">
                  <button id="Cue"><channel>1</channel><controller>10</controller>
                    <last>\(last)</last><lastExt>\(cue)</lastExt>
                  </button>
                </pageSet1><pageSet1 name="Deck \(deck) - Shift"><button id="Shift"/></pageSet1>
                """
            }.joined()
        }
        return Data("""
        <ni-controller-midi-map><current_index>0</current_index>
        <midi-map type="TraktorKontrolS8" name="Hotcues">
          <pageSet1Section1><current_index>\(index)</current_index>\(pages(["A", "C"]))</pageSet1Section1>
          <pageSet1Section3><current_index>0</current_index>\(pages(["B", "D"]))</pageSet1Section3>
        </midi-map></ni-controller-midi-map>
        """.utf8)
    }

    func testAgentExitAndRestartPreserveMappingsAndOriginalBackup() throws {
        let original = deckConfiguration(index: 2, cue: 0)
        let snapshot = try configuration(original)
        try snapshot.begin()
        let stopped = deckConfiguration(index: 0, cue: 127)
        try stopped.write(to: snapshot.source)
        try snapshot.verify()
        XCTAssertEqual(try Data(contentsOf: snapshot.pending), original)

        let restarted = deckConfiguration(index: 0, cue: 127, last: 1)
        try restarted.write(to: snapshot.source)
        try NIConfiguration(support: support, owner: "DJRig").finish()
        XCTAssertEqual(try Data(contentsOf: snapshot.source), restarted)
        let archives = try FileManager.default.contentsOfDirectory(
            at: snapshot.directory, includingPropertiesForKeys: nil
        )
        XCTAssertEqual(archives.count, 1)
        let archive = try XCTUnwrap(archives.first)
        XCTAssertNotEqual(archive, snapshot.pending)
        XCTAssertEqual(try Data(contentsOf: archive), original)
    }

    func testRuntimeUpdatesCannotHideMappingDamageOrInvalidValues() throws {
        let original = deckConfiguration(index: 2, cue: 0)
        let snapshot = try configuration(original)
        try snapshot.begin()
        let current = try XCTUnwrap(String(data: deckConfiguration(index: 0, cue: 127), encoding: .utf8))
        for (before, after) in [
            ("<controller>10", "<controller>11"), ("<channel>1", "<channel>2"),
            ("Deck B - Basic", "Different"), ("<last>0</last>", ""),
            ("<lastExt>127", "<lastExt>128"), ("<lastExt>127", "<lastExt>invalid"),
            ("<last>0</last>", "<last><channel>4</channel></last>"),
            ("<last>0", "<last id=\"new\">1"), ("</midi-map>", ""),
            ("<pageSet1Section1><current_index>0", "<pageSet1Section1><current_index>4"),
            ("<ni-controller-midi-map><current_index>0", "<ni-controller-midi-map><current_index>1")
        ] {
            let changed = Data(current.replacingOccurrences(of: before, with: after).utf8)
            try changed.write(to: snapshot.source)
            XCTAssertThrowsError(try snapshot.finish(), "\(before) → \(after)")
            XCTAssertEqual(try Data(contentsOf: snapshot.pending), original)
            XCTAssertEqual(try Data(contentsOf: snapshot.source), changed)
        }
    }

    func testChangingFeedbackDoesNotPermitChangesOutsideTheAllowedControlPaths() throws {
        let xml = """
        <ni-controller-midi-map><midi-map type="TraktorKontrolS8">
          <controls><knob><last>1</last></knob><wheel><last>1</last></wheel></controls>
          <pageSet1Section1><pageSet1><led><last>1</last></led></pageSet1></pageSet1Section1>
          <pageSet1Section3><pageSet1><button><lastExt>1</lastExt></button></pageSet1></pageSet1Section3>
          <metadata><last>9</last></metadata>
        </midi-map></ni-controller-midi-map>
        """
        let snapshot = try configuration(Data(xml.utf8))
        try snapshot.begin()
        let feedback = xml.replacingOccurrences(of: ">1<", with: ">127<")
        try Data(feedback.utf8).write(to: snapshot.source)
        try snapshot.verify()
        let edited = feedback.replacingOccurrences(of: ">9<", with: ">0<")
        try Data(edited.utf8).write(to: snapshot.source)
        XCTAssertThrowsError(try snapshot.finish())
        XCTAssertEqual(try Data(contentsOf: snapshot.pending), Data(xml.utf8))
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
