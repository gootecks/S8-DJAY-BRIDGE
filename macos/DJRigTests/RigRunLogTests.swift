@testable import DJRig
import XCTest

final class RigRunLogTests: XCTestCase {
    private let build = RigRunLog.Build(version: "1.2.3", build: "17", commit: "0123abc")

    func testRecordsWithoutStartDoNotCreateDirectory() throws {
        let directory = try logDirectory()
        let log = RigRunLog(directory: directory)
        log.record(.scene(.init(visual: .syphon)))
        log.finish()
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }

    func testComposedScenesLogAllPresentLayersWithoutPublicCopyOrProducerIdentifiers() throws {
        let directory = try logDirectory()
        let log = RigRunLog(directory: directory, build: build)
        log.start()
        log.record(.scene(.init(visual: .syphon, clock: .countdown, nowPlaying: true)))
        log.record(.scene(.init(visual: .syphon, clock: .celebration)))
        log.record(.scene(.init(visual: .syphon, nowPlaying: true)))
        log.finish()

        let scenes = try readLatest(in: directory).split(separator: "\n").compactMap { line in
            line.range(of: "audience-scene ").map { String(line[$0.upperBound...]) }
        }
        XCTAssertEqual(scenes, [
            "scene=composition visual=syphon clock=countdown now_playing=true",
            "scene=composition visual=syphon clock=celebration now_playing=false",
            "scene=composition visual=syphon clock=off now_playing=true"
        ])
    }

    func testRotationKeepsFiveBoundedPrivateSegmentsAndLeavesOtherFiles() throws {
        let directory = try logDirectory()
        let limit = 320
        let log = RigRunLog(directory: directory, build: build, maxBytes: limit)
        log.start()
        for hertz in 10000 ..< 10050 {
            log.record(.opened(preview: false, width: 2560, height: 1440, hertz: hertz))
        }
        log.finish()

        let segments = try logFiles(in: directory)
        XCTAssertEqual(segments.count, 5)
        for url in segments {
            let data = try Data(contentsOf: url)
            XCTAssertLessThanOrEqual(data.count, limit)
            XCTAssertEqual(data.last, 10)
            let text = try XCTUnwrap(String(data: data, encoding: .utf8))
            XCTAssertTrue(text.contains("continuation version=1.2.3 build=17 commit=0123abc"))
            XCTAssertEqual(try permissions(of: url), 0o600)
        }
        XCTAssertEqual(try permissions(of: directory), 0o700)
        let tail = try readLatest(in: directory)
        XCTAssertTrue(tail.contains("hertz=10049\n"))
        XCTAssertTrue(tail.hasSuffix(" normal-termination\n"))
        let retained = try segments.map { try String(contentsOf: $0, encoding: .utf8) }.joined()
        XCTAssertFalse(retained.contains("hertz=10000\n"))

        let unrelated = directory.appendingPathComponent("rig-my-notes.log")
        try Data("leave this alone".utf8).write(to: unrelated)
        let next = RigRunLog(directory: directory, build: build, maxBytes: limit)
        next.start()
        next.finish()
        XCTAssertEqual(try String(contentsOf: unrelated, encoding: .utf8), "leave this alone")
        XCTAssertEqual(try logFiles(in: directory).count, 5)
    }

    func testStorageFailureIsNonfatalAndDoesNotReplaceExistingFile() throws {
        let directory = try logDirectory()
        let sentinel = Data("not a directory".utf8)
        try sentinel.write(to: directory)
        let log = RigRunLog(directory: directory, build: build)
        log.start()
        log.record(.scene(.init(visual: .syphon)))
        log.finish()
        XCTAssertEqual(try Data(contentsOf: directory), sentinel)
    }

    func testRelaunchDistinguishesMissingMarkerFromNormalTermination() throws {
        let directory = try logDirectory()
        let queue = DispatchQueue(label: "run-log.test.incomplete")
        var prior: RigRunLog? = RigRunLog(directory: directory, build: build, queue: queue)
        prior?.start()
        prior?.record(.scene(.init(visual: .syphon)))
        queue.sync {}
        XCTAssertTrue(try readLatest(in: directory).hasSuffix(" audience-scene scene=syphon\n"))
        // Drop the writer without finishing: the persisted file remains without its exit marker.
        prior = nil

        let second = RigRunLog(directory: directory, build: build)
        second.start()
        second.finish()
        let secondLog = try readLatest(in: directory)
        XCTAssertTrue(secondLog.contains(" prior-run-no-normal-termination\n"))
        XCTAssertTrue(secondLog.hasSuffix(" normal-termination\n"))

        let third = RigRunLog(directory: directory, build: build)
        third.start()
        third.finish()
        XCTAssertFalse(try readLatest(in: directory).contains("prior-run-no-normal-termination"))
    }

    func testConcurrentWriterIsNotReportedAsAnIncompletePriorRun() throws {
        let directory = try logDirectory()
        let queue = DispatchQueue(label: "run-log.test.active")
        let active = RigRunLog(directory: directory, build: build, queue: queue)
        defer { active.finish() }
        active.start()
        queue.sync {}
        XCTAssertNotNil(try logFiles(in: directory).first)

        let overlapping = RigRunLog(directory: directory, build: build)
        overlapping.start()
        overlapping.finish()
        XCTAssertEqual(try logFiles(in: directory).count, 2)
        let latest = try readLatest(in: directory)
        XCTAssertFalse(latest.contains("prior-run-no-normal-termination"))
        XCTAssertTrue(latest.hasSuffix(" normal-termination\n"))
    }

    func testLogContainsOnlyAllowlistedFieldsWithUTCTimestampsAndPID() throws {
        let directory = try logDirectory()
        let sensitive = "Private Track /Users/guest/Private 1b88192a-41ac-456c-9d09-08db765230de\nInjected"
        let invalid = RigRunLog.Build(version: sensitive, build: "123\(sensitive)", commit: sensitive)
        let log = RigRunLog(directory: directory, build: invalid)
        let summary = AudienceVisualMetrics.Summary(
            elapsed: 5, accepted: 18, width: 1920, height: 1080, maxSample: 0.004, published: 15
        )
        log.start()
        log.record(.opened(preview: true, width: 1920, height: 1080, hertz: 60))
        log.record(.scene(.init(visual: .syphon)))
        log.record(.visual(summary))
        log.record(.closed(.quit))
        log.finish()
        log.finish()

        let contents = try readLatest(in: directory)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let expectedPID = "pid=\(ProcessInfo.processInfo.processIdentifier)"
        let events = try contents.split(separator: "\n").map { line in
            let fields = line.split(separator: " ", maxSplits: 2)
            XCTAssertEqual(fields.count, 3)
            let timestamp = try XCTUnwrap(fields.first)
            XCTAssertTrue(timestamp.hasSuffix("Z"))
            XCTAssertNotNil(formatter.date(from: String(timestamp)))
            XCTAssertEqual(fields.dropFirst().first.map { String($0) }, expectedPID)
            return try String(XCTUnwrap(fields.last))
        }
        XCTAssertEqual(events, [
            "launch version=unknown build=unknown commit=unknown",
            "audience-opened preview=true width=1920 height=1080 hertz=60",
            "audience-scene scene=syphon",
            "visual elapsed_ms=5000.00 accepted=18 waiting=0 slow=0 rejected=0 lost=0 unavailable=0"
                + " input_px=1920x1080 max_sample_ms=4.00 app_published=15 fallbacks=0",
            "audience-closed reason=quit",
            "normal-termination"
        ])
        for value in ["Private Track", "/Users/guest", "1b88192a", "Injected", directory.path] {
            XCTAssertFalse(contents.contains(value))
        }
    }

    func testPrivateArmGateAndDeckFeedSchemasOmitIdentifiersAndFreeText() throws {
        let directory = try logDirectory()
        let log = RigRunLog(directory: directory, build: build)
        log.start()
        log.record(.armGate(
            locked: false, armed: false, selected: 32_409_261, eligible: [32_409_262], reason: "stale_selection"
        ))
        log.record(.armGate(
            locked: true, armed: false, selected: 32_409_262, eligible: [32_409_262], reason: "Display Name\ninjected"
        ))
        log.record(.deckFeed(.connection(.upgraded, session: nil)))
        log.record(.deckFeed(.firstSource(
            session: 1, sequence: 42, state: .receiving, transport: .under250, age: .under1000
        )))
        log.record(.deckFeed(.deckReadout(
            session: 1, deck: 2, sequence: 43,
            projection: .init(snapshot: .stale, freshReading: .unavailable, age: .expired)
        )))
        log.finish()

        let contents = try readLatest(in: directory)
        let events = contents.split(separator: "\n").compactMap { $0.split(separator: " ", maxSplits: 2).last }
        XCTAssertEqual(Array(events.dropFirst().dropLast()), [
            "audience-arm-gate locked=false armed=false selected=ineligible eligible_count=1 reason=stale_selection",
            "audience-arm-gate locked=true armed=false selected=eligible eligible_count=1 reason=unknown",
            "deck-feed-connection outcome=upgraded session=none",
            """
            deck-feed-first-source schema=deck-state/2 session=1 seq=42 state=receiving \
            transport=lt250ms age=250to999ms
            """,
            "deck-feed-readout session=1 deck=2 seq=43 snapshot=stale fresh_reading=unavailable age=ge1000ms"
        ])
        for value in ["32409261", "32409262", "Display Name", "injected"] {
            XCTAssertFalse(contents.contains(value))
        }
    }

    private func logDirectory() throws -> URL {
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: temporary) }
        return temporary.appendingPathComponent("Run Logs", isDirectory: true)
    }

    private func logFiles(in directory: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { url in
                let name = url.lastPathComponent
                return name.hasPrefix("rig-") && name.hasSuffix(".log") && name.dropFirst(4).prefix(20)
                    .allSatisfy(\.isNumber)
            }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func readLatest(in directory: URL) throws -> String {
        let latest = try XCTUnwrap(logFiles(in: directory).last)
        return try String(contentsOf: latest, encoding: .utf8)
    }

    private func permissions(of url: URL) throws -> Int? {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes[.posixPermissions] as? NSNumber)?.intValue
    }
}
