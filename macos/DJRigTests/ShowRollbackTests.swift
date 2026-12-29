@testable import DJRig
import XCTest

@MainActor
final class ShowRollbackTests: XCTestCase {
    private struct Fixture {
        let store: ShowArchiveStore
        let date = Date(timeIntervalSince1970: 1_700_000_000)

        var live: URL {
            store.directory.appendingPathComponent("live.json")
        }

        func revisionURL(_ id: String) -> URL {
            store.directory.appendingPathComponent("revisions/\(id).json")
        }

        @MainActor
        func open() -> RigShows {
            RigShows(store: store, now: { date })
        }
    }

    private func makeFixture(live: ShowDocument) throws -> Fixture {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("rollback-\(UUID())")
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let fixture = Fixture(store: ShowArchiveStore(directory: directory))
        try fixture.store.saveLive(live)
        return fixture
    }

    private func seedHistory(_ fixture: Fixture) throws -> [String] {
        try (1 ... 50).map { index in
            try fixture.store.saveRevision(ShowDocument(name: "Show \(index)"), note: "", date: fixture.date).id
        }
    }

    func testConfirmConsumesOnlyItsOwnRequestBeforeWritingOnce() throws {
        let original = ShowDocument(name: "Show")
        let fixture = try makeFixture(live: original)
        let shows = fixture.open()
        let next = ShowDocument(name: "Evening")
        try shows.stageComposition(next)
        let promote = ShowConfirmation(action: .promote(next, baseRevision: shows.liveRevision))
        var pending: ShowConfirmation? = promote
        shows.onPromote = { _ in XCTAssertNil(pending) }
        _ = try promote.take(from: &pending)?.apply(to: shows, note: "")
        XCTAssertEqual(try fixture.store.loadLive(), next)
        XCTAssertEqual(fixture.store.revisions().map(\.id), ["000001"])
        XCTAssertNil(promote.take(from: &pending))

        let revision = try XCTUnwrap(shows.revisions.first)
        let review = ShowRevisionReview(
            revision: revision, preview: ShowPreview(document: original, shows: shows),
            liveRevision: shows.liveRevision
        )
        let restore = ShowConfirmation(action: .restore(review))
        pending = restore
        XCTAssertNil(promote.take(from: &pending))
        _ = try restore.take(from: &pending)?.apply(to: shows, note: "")
        XCTAssertNil(restore.take(from: &pending))
        XCTAssertEqual(try fixture.store.loadLive(), original)
        XCTAssertEqual(fixture.store.revisions().map(\.id), ["000002", "000001"])

        try shows.stageComposition(next)
        pending = ShowConfirmation(action: .promote(next, baseRevision: shows.liveRevision))
        XCTAssertNil(promote.take(from: &pending))
        XCTAssertNotNil(pending)
        XCTAssertEqual(fixture.store.revisions().map(\.id), ["000002", "000001"])
    }

    func testOlderSessionCannotPromoteOverNewerRestore() throws {
        let fixture = try makeFixture(live: ShowDocument(name: "Afternoon"))
        let original = ShowDocument(name: "Show")
        let revision = try fixture.store.saveRevision(original, note: "", date: fixture.date)
        let older = fixture.open()
        try older.stageComposition(ShowDocument(name: "Evening"))
        try fixture.open().restore(revision: revision.id)

        XCTAssertThrowsError(try older.promote())
        XCTAssertEqual(try fixture.store.loadLive(), original)
        XCTAssertEqual(fixture.store.revisions().map(\.id), ["000002", "000001"])
    }

    func testRestoreInvalidatesStagingEvenWhenLiveContentsMatchAcrossRestart() throws {
        let original = ShowDocument(name: "Show")
        let fixture = try makeFixture(live: original)
        let revision = try fixture.store.saveRevision(original, note: "", date: fixture.date)
        let shows = fixture.open()
        let next = ShowDocument(name: "Evening")
        try shows.stageComposition(next)
        let request = ShowConfirmation(action: .promote(next, baseRevision: shows.liveRevision))
        var pending: ShowConfirmation? = request
        try shows.restore(revision: revision.id)

        XCTAssertThrowsError(try request.take(from: &pending)?.apply(to: shows, note: ""))
        XCTAssertThrowsError(try shows.promote())
        let reopened = fixture.open()
        XCTAssertThrowsError(try reopened.promote())
        XCTAssertEqual(try fixture.store.loadLive(), original)
        XCTAssertEqual(fixture.store.revisions().map(\.id), ["000002", "000001"])

        try reopened.stageComposition(next)
        try reopened.promote()
        XCTAssertEqual(try fixture.store.loadLive(), next)
    }

    func testEditingStalePreviewKeepsItsBaseAfterRestore() throws {
        let original = ShowDocument(name: "Show")
        let fixture = try makeFixture(live: original)
        let revision = try fixture.store.saveRevision(original, note: "", date: fixture.date)
        let shows = fixture.open()
        let evening = ShowDocument(
            name: "Evening", equipment: [ShowEquipment(id: "pad", kind: "pads", label: "Guest")]
        )
        _ = try shows.importPackage(data: ShowArchive.encode(evening))
        try shows.restore(revision: revision.id)

        try shows.resolveEquipment(["pad": "launchpad"])
        XCTAssertTrue(shows.unresolvedEquipment.isEmpty)
        XCTAssertTrue(shows.stagedIsOutdated)
        XCTAssertThrowsError(try shows.promote())
        try shows.stage(bindings: [], macros: [], layout: nil)
        XCTAssertTrue(shows.stagedIsOutdated)
        XCTAssertThrowsError(try shows.promote())
        var draft = try XCTUnwrap(shows.staged)
        draft.modules.append(ShowModule(id: "warm", deckMode: nil, footer: .status, theme: nil))
        try shows.stageComposition(draft, editingPreview: true)
        let reopened = fixture.open()
        XCTAssertEqual(reopened.staged, draft)
        XCTAssertTrue(reopened.stagedIsOutdated)
        XCTAssertThrowsError(try reopened.promote())
        XCTAssertEqual(try fixture.store.loadLive(), original)
        XCTAssertEqual(fixture.store.revisions().map(\.id), ["000002", "000001"])
    }

    func testDraftCannotOverwriteReplacementWithSameName() throws {
        let original = ShowDocument(name: "Evening")
        let fixture = try makeFixture(live: original)
        let shows = fixture.open()
        try shows.stageComposition(original)
        let draft = shows.draftBase

        let added = RigBinding(id: "guest", control: "left.button.2", scope: .device, match: "s8", native: "coach")
        let replacement = ShowDocument(name: original.name, bindings: [added])
        try shows.stageComposition(replacement)

        XCTAssertThrowsError(try shows.stage(bindings: [], macros: [], layout: nil, from: draft))
        XCTAssertEqual(fixture.open().staged, replacement)
        try shows.stage(bindings: [], macros: [], layout: nil, from: shows.draftBase)
        XCTAssertEqual(fixture.open().staged, original)
    }

    func testDraftCannotStageOverIdenticalLiveContentsAfterRestore() throws {
        let original = ShowDocument(name: "Afternoon")
        let fixture = try makeFixture(live: original)
        let revision = try fixture.store.saveRevision(original, note: "", date: fixture.date)
        let shows = fixture.open()
        let draft = shows.draftBase

        try shows.restore(revision: revision.id)

        XCTAssertEqual(shows.active, original)
        XCTAssertThrowsError(try shows.stage(bindings: [], macros: [], layout: nil, from: draft))
        XCTAssertNil(fixture.open().staged)
        try shows.stage(bindings: [], macros: [], layout: nil, from: shows.draftBase)
        XCTAssertEqual(fixture.open().staged, original)
    }
}

extension ShowRollbackTests {
    func testFailedLiveWriteKeepsFullHistoryAndStagingAcrossRestart() throws {
        let files = FileManager.default
        let original = ShowDocument(name: "Original")
        let next = ShowDocument(name: "Next")
        let fixture = try makeFixture(live: original)
        let ids = try seedHistory(fixture)
        let shows = fixture.open()
        _ = try shows.importPackage(data: ShowArchive.encode(next))
        var applied = false
        shows.onPromote = { _ in applied = true }

        let savedLive = fixture.store.directory.appendingPathComponent("saved-live.json")
        try files.moveItem(at: fixture.live, to: savedLive)
        try files.createDirectory(at: fixture.live, withIntermediateDirectories: false)
        try Data([1]).write(to: fixture.live.appendingPathComponent("sentinel"))

        XCTAssertThrowsError(try shows.promote()) {
            guard case .ioFailure? = $0 as? ShowError else { return XCTFail("Expected live write failure") }
        }
        XCTAssertEqual(shows.active, original)
        XCTAssertEqual(shows.staged, next)
        XCTAssertFalse(applied)
        XCTAssertEqual(fixture.store.revisions().map(\.id), Array(ids.reversed()))
        XCTAssertEqual(try fixture.store.document(revision: ids[0]).1.name, "Show 1")

        try files.removeItem(at: fixture.live)
        try files.moveItem(at: savedLive, to: fixture.live)
        let restarted = fixture.open()
        XCTAssertEqual(restarted.active, original)
        XCTAssertEqual(restarted.staged, next)
        XCTAssertEqual(restarted.revisions.map(\.id), Array(ids.reversed()))

        try restarted.promote()
        let promoted = fixture.open()
        XCTAssertEqual(promoted.active, next)
        XCTAssertNil(promoted.staged)
        XCTAssertEqual(promoted.revisions.map(\.id), ["000051"] + Array(ids.dropFirst().reversed()))
        XCTAssertEqual(try fixture.store.document(revision: "000051").1, original)
        XCTAssertThrowsError(try fixture.store.document(revision: ids[0])) {
            XCTAssertEqual($0 as? ShowError, .missingRevision)
        }
    }

    func testPromotionPreservesUnsupportedAndDamagedRecordsOutsideCap() throws {
        let original = ShowDocument(name: "Original")
        let fixture = try makeFixture(live: original)
        let old = ShowDocument(name: "Future")
        try fixture.store.saveRevision(old, note: "", date: fixture.date)
        let first = fixture.revisionURL("000001")
        let malformed = Data("not JSON".utf8)
        try malformed.write(to: first)

        try fixture.store.saveRevision(old, note: "", date: fixture.date)
        let second = fixture.revisionURL("000002")
        var mismatch = try revisionObject(at: second)
        mismatch["document"] = ["schema": old.schema, "version": old.version, "name": "Other"]
        let mismatched = try JSONSerialization.data(withJSONObject: mismatch)
        try mismatched.write(to: second)

        let ids = try seedHistory(fixture)
        let futureRevision = try fixture.store.saveRevision(old, note: "", date: fixture.date)
        let futureURL = fixture.revisionURL(futureRevision.id)
        var record = try revisionObject(at: futureURL)
        var metadata = try XCTUnwrap(record["revision"] as? [String: Any])
        metadata["version"] = ShowDocument.formatVersion + 1
        record["revision"] = metadata
        record["document"] = ["unrecognizedFutureShape": true]
        let future = try JSONSerialization.data(withJSONObject: record)
        try future.write(to: futureURL)
        let lastDamaged = fixture.revisionURL("000054")
        try malformed.write(to: lastDamaged)

        let shows = fixture.open()
        XCTAssertTrue(shows.revisions.contains { $0.id == futureRevision.id })
        XCTAssertThrowsError(try shows.restore(revision: futureRevision.id)) {
            guard case .unsupported? = $0 as? ShowError else { return XCTFail("Expected newer-version refusal") }
        }
        XCTAssertThrowsError(try shows.restore(revision: "000002"))
        XCTAssertThrowsError(try shows.restore(revision: "000001"))
        XCTAssertEqual(try fixture.store.loadLive(), original)

        let next = ShowDocument(name: "Next")
        _ = try shows.importPackage(data: ShowArchive.encode(next))
        try shows.promote()
        XCTAssertEqual(try fixture.store.loadLive(), next)
        XCTAssertEqual(try fixture.store.document(revision: "000055").1, original)
        XCTAssertThrowsError(try fixture.store.document(revision: ids[0])) {
            XCTAssertEqual($0 as? ShowError, .missingRevision)
        }
        for id in ids.dropFirst() {
            XCTAssertEqual(try fixture.store.document(revision: id).0.id, id)
        }
        XCTAssertEqual(try Data(contentsOf: first), malformed)
        XCTAssertEqual(try Data(contentsOf: second), mismatched)
        XCTAssertEqual(try Data(contentsOf: futureURL), future)
        XCTAssertEqual(try Data(contentsOf: lastDamaged), malformed)
    }

    func testRestoresBoundedLegacyEnvelopeWhenLiveIsDamaged() throws {
        let original = ShowDocument(name: "Original")
        let fixture = try makeFixture(live: original)
        let revision = try fixture.store.saveRevision(original, note: "", date: fixture.date)
        let url = fixture.revisionURL(revision.id)
        var data = try Data(contentsOf: url)
        // JSON whitespace models legacy pretty-printing overhead beyond the package's bound.
        data.append(Data(repeating: 0x20, count: ShowLimits.packageBytes))
        try data.write(to: url)
        try Data("not JSON".utf8).write(to: fixture.live)
        let reopened = fixture.open()
        XCTAssertFalse(reopened.loadIssues.isEmpty)
        try reopened.restore(revision: revision.id)
        XCTAssertEqual(fixture.open().active, original)

        data.append(Data(repeating: 0x20, count: ShowLimits.packageBytes))
        try data.write(to: url)
        XCTAssertThrowsError(try fixture.open().restore(revision: revision.id)) {
            XCTAssertEqual($0 as? ShowError, .tooLarge("The revision"))
        }
        XCTAssertEqual(try fixture.store.loadLive(), original)
        XCTAssertEqual(try Data(contentsOf: url), data)
    }

    func testNumberExhaustionPreservesOccupiedLastSlot() throws {
        let original = ShowDocument(name: "Original")
        let fixture = try makeFixture(live: original)
        let last = fixture.revisionURL("999999")
        let occupied = Data("interrupted revision".utf8)
        try occupied.write(to: last)
        let shows = fixture.open()
        _ = try shows.importPackage(data: ShowArchive.encode(ShowDocument(name: "Next")))
        XCTAssertThrowsError(try shows.promote())
        XCTAssertEqual(try fixture.store.loadLive(), original)
        XCTAssertEqual(try Data(contentsOf: last), occupied)
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: last.deletingLastPathComponent().path),
            ["999999.json"]
        )
    }

    private func revisionObject(at url: URL) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }
}
