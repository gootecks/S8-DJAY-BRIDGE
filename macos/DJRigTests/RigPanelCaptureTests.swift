import CryptoKit
import Darwin
@testable import DJRig
import Foundation
import S8Views
import XCTest

final class RigPanelCaptureTests: XCTestCase {
    @MainActor
    func testProducerFixtureChangesOnlyItsSelectedPanel() throws {
        let url = try XCTUnwrap(Bundle.module.url(
            forResource: "deck-state-v2.fixtures", withExtension: "json", subdirectory: "Fixtures"
        ))
        let fixture = try HubFrame.makeDecoder().decode([HubFrame].self, from: Data(contentsOf: url))
        let selection = RigSelection(left: 3, right: 4) // The fixture plays on C/D; live captures use A/B.
        let paused = try replay(fixture, through: 10, selection: selection)
        let inferred = try replay(fixture, through: 11, selection: selection)
        let both = try replay(fixture, through: 12, selection: selection)
        XCTAssertEqual(paused.readout.deckReadings[4]?.observedPlaying, false)
        XCTAssertTrue(inferred.pair.right.playing)
        XCTAssertTrue(inferred.pair.right.playbackInferred)
        XCTAssertEqual(inferred.pair.right.title, try XCTUnwrap(paused.pair.right.title))
        XCTAssertEqual(inferred.pair.right.elapsed, 30.21)
        XCTAssertNil(inferred.readout.deckReadings[4]?.observedPlaying)

        let pausedFrames = try capture(paused.pair.pages)
        let inferredFrames = try capture(inferred.pair.pages)
        let bothFrames = try capture(both.pair.pages)
        XCTAssertEqual(pausedFrames[.left]?.digest, inferredFrames[.left]?.digest)
        XCTAssertNotEqual(pausedFrames[.right]?.digest, inferredFrames[.right]?.digest)
        XCTAssertNotEqual(inferredFrames[.left]?.digest, bothFrames[.left]?.digest)
        XCTAssertEqual(inferredFrames[.right]?.digest, bothFrames[.right]?.digest)
    }

    func testPageRecordsAreTheRendererBytesForEachSideAndPage() throws {
        let deck = DeckSnapshot(
            deck: 3, title: "Left title", artist: "Artist", elapsed: 12, duration: 200, playing: true
        )
        let partner = DeckSnapshot(deck: 1, title: "Partner", elapsed: 30, duration: 100)
        let list = RigList(source: "Local", rows: [
            RigListRow(id: "a", title: "One", subtitle: "Artist"),
            RigListRow(id: "b", title: "Two", subtitle: "Artist")
        ], selection: 1, message: nil)
        let left = RigPageInput(page: .deck, deck: deck, partner: partner)
        let right = RigPageInput(page: .browser, deck: DeckSnapshot(deck: 4), list: list)
        let records = try capture((left: left, right: right))
        for (side, input) in [(PanelSide.left, left), (PanelSide.right, right)] {
            let record = try XCTUnwrap(records[side])
            let expected = try XCTUnwrap(S8Record.make(panel: side, bitmap: RigPageRenderer.render(input)))
            XCTAssertEqual(record.digest, SHA256.hash(data: expected).map { String(format: "%02x", $0) }.joined())
        }
        // The browser page must differ from the same deck's deck page, or the page input was ignored.
        let deckAgain = try capture((left: left, right: RigPageInput(page: .deck, deck: DeckSnapshot(deck: 4))))
        XCTAssertNotEqual(records[.right]?.digest, deckAgain[.right]?.digest)
        XCTAssertEqual(records[.left]?.digest, deckAgain[.left]?.digest)
    }

    @MainActor
    func testCapturedPanels() throws {
        let environment = ProcessInfo.processInfo.environment
        let input = environment["RIG_PANEL_CAPTURE_INPUT"]
        let output = environment["RIG_PANEL_CAPTURE_OUTPUT"]
        let cutoff = environment["RIG_PANEL_CAPTURE_SEQUENCE"]
        guard input != nil || output != nil || cutoff != nil else {
            throw XCTSkip("Set RIG_PANEL_CAPTURE_INPUT and RIG_PANEL_CAPTURE_OUTPUT to replay a live capture")
        }
        guard let input, !input.isEmpty, let output, !output.isEmpty else {
            throw CaptureFailure("Both RIG_PANEL_CAPTURE_INPUT and RIG_PANEL_CAPTURE_OUTPUT are required")
        }
        let sequence = try cutoff.map { text in
            guard let number = UInt64(text), number > 0 else {
                throw CaptureFailure("RIG_PANEL_CAPTURE_SEQUENCE must be a positive integer")
            }
            return number
        }
        let frames = try readNDJSON(URL(fileURLWithPath: input))
        let result = try replay(frames, through: sequence, selection: RigSelection())
        let records = try capture(result.pair.pages)
        let folder = URL(fileURLWithPath: output, isDirectory: true)
        try save(records, from: result, to: folder)
        let pair = result.pair
        let coach = RigPageInput(page: .coach, deck: pair.left, partner: pair.right)
        let requests = RigPageInput(
            page: .requests, deck: pair.right,
            list: RigList(source: "Requests", rows: [], selection: nil, message: "No requests")
        )
        let pages = try capture((left: coach, right: requests))
        for (side, name) in [(PanelSide.left, "coach"), (.right, "requests")] {
            let record = try XCTUnwrap(pages[side])
            XCTAssertTrue(record.bitmap.writePNG(to: folder.appendingPathComponent("\(name).png")))
        }
    }
}

@MainActor
extension RigPanelCaptureTests {
    func testRapidReversalRestoresTheHighlightWithoutChangingThePartner() async throws {
        let tracks = (0 ..< 4096).map { index in
            BrowserTrack(
                id: String(index), title: String(format: "Recording %04d", index),
                artist: "Library", genre: "", bpm: nil, key: nil
            )
        }
        let library = RigCatalog(tracks: RigCatalog.entries(tracks), playlists: [], history: [], historyMissing: 0)
        let browser = RigBrowser(queues: RigQueues(), linked: nil, loader: { library })
        browser.open()
        await browser.settle()
        let partner = RigPageInput(page: .deck, deck: DeckSnapshot(deck: 2, title: "Partner", playing: true))
        var previous: [PanelSide: CapturedRecord]?
        var last = DispatchTime.now().uptimeNanoseconds
        var times = [UInt64]()
        var gaps = [UInt64]()
        var cursor = 0
        for delta in [1, 1, 1, 1, 1, 1, 1, 1, -1, 1, -1, 1, -1, -1, -1, -1, -1, -1, -1, -1] {
            let start = DispatchTime.now().uptimeNanoseconds
            browser.move(delta, on: .browser)
            let list = browser.list(for: .browser)
            let page = RigPageInput(page: .browser, deck: DeckSnapshot(deck: 1), list: list)
            let frames = try capture((left: page, right: partner))
            let finish = DispatchTime.now().uptimeNanoseconds
            times.append(finish - start)
            gaps.append(finish - last)
            last = finish
            cursor += delta
            let selected = try XCTUnwrap(list.selection)
            XCTAssertEqual(list.rows[selected].title, String(format: "Recording %04d", cursor))
            if let previous {
                XCTAssertNotEqual(previous[.left]?.digest, frames[.left]?.digest)
                XCTAssertEqual(previous[.right]?.digest, frames[.right]?.digest)
            }
            previous = frames
        }
        times.sort()
        let worst = try XCTUnwrap(gaps.max())
        print("Local move to pair pipe readback (ns): p50 \(times[9]), p95 \(times[18]), max pair gap \(worst)")
    }
}

private struct CaptureFailure: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) {
        self.description = description
    }
}

private func readNDJSON(_ url: URL) throws -> [HubFrame] {
    let file = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard file.isRegularFile == true, let size = file.fileSize, (1 ... 16 * 1024 * 1024).contains(size) else {
        throw CaptureFailure("Expected a nonempty regular NDJSON file of at most 16 MiB")
    }
    let data = try Data(contentsOf: url)
    let decoder = HubFrame.makeDecoder()
    var frames: [HubFrame] = []
    let lines = data.split(separator: 0x0A, maxSplits: 10000, omittingEmptySubsequences: false)
    for (offset, line) in lines.enumerated() {
        if line.allSatisfy({ $0 == 0x0D || $0 == 0x20 || $0 == 0x09 }) {
            continue
        }
        guard line.count <= 16 * 1024, frames.count < 10000 else {
            throw CaptureFailure("Line \(offset + 1): capture limit is 16 KiB per message and 10,000 messages")
        }
        do {
            try frames.append(decoder.decode(HubFrame.self, from: line))
        } catch {
            throw CaptureFailure("Line \(offset + 1): \(error)")
        }
    }
    return frames
}

@MainActor
private final class CaptureFeed: RigFeeding {
    private var state = RigFeedState()
    private(set) var now: Double

    init(baseline: Double) {
        now = baseline
    }

    func start() {
        state = RigFeedState(phase: .open, requestedAt: now, openedAt: now)
    }

    func stop() {
        state = RigFeedState()
    }

    func snapshot() -> RigReadout {
        state.snapshot(at: now)
    }

    func receive(_ frame: HubFrame, published: Double) {
        // Preserve source timestamps/ages while advancing the replay clock without wall-time delays.
        now = max(now, published)
        state.receive(frame, at: now)
    }
}

private struct ReplayResult {
    let timing: HubFrame.Timing
    let now: Double
    let readout: RigReadout
    let pair: RigDeckPair
}

@MainActor
private func replay(_ frames: [HubFrame], through cutoff: UInt64?, selection: RigSelection) throws -> ReplayResult {
    guard let first = frames.first, case let .source(_, baseline) = first.payload else {
        throw CaptureFailure("The first capture message must be a deck-state/2 source baseline")
    }
    let feed = CaptureFeed(baseline: baseline.published)
    let session = RigSession(feed: feed)
    session.start()
    defer { session.stop() }
    var last = baseline
    var sequence: UInt64 = 0
    var readout: RigReadout?
    for frame in frames {
        let timing: HubFrame.Timing
        switch frame.payload {
        case let .source(_, value), let .deck(_, value): timing = value
        case .ignored: continue
        case .incompatible: throw CaptureFailure("Expected only deck-state/2 messages")
        }
        guard timing.sessionId == baseline.sessionId, timing.sequence > sequence else {
            throw CaptureFailure("Expected one session in strictly increasing sequence order at \(timing.sequence)")
        }
        sequence = timing.sequence
        last = timing
        feed.receive(frame, published: timing.published)
        readout = session.sample(running: true, selection: selection)
        if sequence == cutoff {
            break
        }
    }
    if let cutoff, sequence != cutoff {
        throw CaptureFailure("Sequence \(cutoff) is not in the capture")
    }
    var delivery = RigPanelOutput()
    let pair = try XCTUnwrap(delivery.next(session.selectedPanelPair))
    return try ReplayResult(timing: last, now: feed.now, readout: XCTUnwrap(readout), pair: pair)
}

private struct CapturedRecord {
    let bitmap: Bitmap
    let digest: String

    init(_ bytes: Data, side: PanelSide) throws {
        guard bytes.prefix(S8Record.headerSize).elementsEqual(S8Record.header(panel: side)) else {
            throw CaptureFailure("Invalid S8Record header for \(side)")
        }
        // Match the bridge's full literal wrapper; the pixels come only from the pipe.
        var literal = S8Frame.header(screen: side) + [0x00, 0x00, 0xFF, 0x00]
        literal.reserveCapacity(S8Frame.size)
        literal.append(contentsOf: bytes.dropFirst(S8Record.headerSize))
        literal.append(contentsOf: S8Frame.footer(screen: side))
        bitmap = try XCTUnwrap(S8Frame.decodeLiteral(literal))
        digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }
}

private extension RigDeckPair {
    var pages: (left: RigPageInput, right: RigPageInput) {
        (RigPageInput(page: .deck, deck: left), RigPageInput(page: .deck, deck: right))
    }
}

private func capture(_ pair: (left: RigPageInput, right: RigPageInput)) throws -> [PanelSide: CapturedRecord] {
    let pipe = Pipe()
    let reader = pipe.fileHandleForReading
    let writer = try PanelOutput(input: pipe.fileHandleForWriting) { error in
        XCTFail("PanelOutput write failed: \(error)")
    }
    defer {
        writer.close()
        try? reader.close()
    }
    writer.present(left: pair.left, right: pair.right)
    let data = try readPipe(reader, upTo: 2 * S8Record.size)
    guard data.count == 2 * S8Record.size else { throw CaptureFailure("Incomplete S8Record pair") }
    writer.close() // Only close after both complete records; closing discards pending frames.
    guard try readPipe(reader, upTo: 1).isEmpty else { throw CaptureFailure("Unexpected trailing panel data") }

    var records: [PanelSide: CapturedRecord] = [:]
    for offset in stride(from: 0, to: data.count, by: S8Record.size) {
        guard let side = PanelSide(rawValue: data[offset + 4]), records[side] == nil else {
            throw CaptureFailure("Invalid or duplicate panel in S8Record pair")
        }
        records[side] = try CapturedRecord(data[offset ..< offset + S8Record.size], side: side)
    }
    return records
}

private func readPipe(_ reader: FileHandle, upTo limit: Int) throws -> Data {
    let descriptor = reader.fileDescriptor
    let deadline = DispatchTime.now() + .seconds(5)
    var data = Data(count: limit)
    let received = try data.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) in
        var offset = 0
        while offset < limit {
            var event = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            let now = DispatchTime.now()
            guard now < deadline else { throw CaptureFailure("Timed out draining the PanelOutput pipe") }
            let millis = (deadline.uptimeNanoseconds - now.uptimeNanoseconds + 999_999) / 1_000_000
            let ready = poll(&event, 1, Int32(millis))
            if ready == -1, errno == EINTR {
                continue
            }
            guard ready != -1 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
            guard ready > 0 else { throw CaptureFailure("Timed out draining the PanelOutput pipe") }
            let count = read(descriptor, buffer.baseAddress!.advanced(by: offset), limit - offset)
            if count == -1, errno == EINTR {
                continue
            }
            guard count >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
            if count == 0 {
                break
            }
            offset += count
        }
        return offset
    }
    data.count = received
    return data
}

private struct CaptureMetadata: Encodable {
    struct Panel: Encodable {
        let file: String
        let recordSHA256: String
        let snapshot: DeckSnapshot
        let loadGeneration: UInt64?
        let observationAgeMilliseconds: Double?
        let observedPlaying: Bool?
    }

    let sequence: UInt64
    let sessionId: String
    let publishedMonotonicMs: Double
    let replayMonotonicMs: Double
    let health: String
    let panels: [Panel]
}

private func save(_ records: [PanelSide: CapturedRecord], from result: ReplayResult, to folder: URL) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let sides: [(side: PanelSide, snapshot: DeckSnapshot)] = [
        (.left, result.pair.left), (.right, result.pair.right)
    ]
    let panels = try sides.map { side in
        let record = try XCTUnwrap(records[side.side])
        let destination = folder.appendingPathComponent(side.side == .left ? "left.png" : "right.png")
        guard record.bitmap.writePNG(to: destination) else {
            throw CaptureFailure("Could not write \(destination.path)")
        }
        let reading = result.readout.deckReadings[side.snapshot.deck]
        return CaptureMetadata.Panel(
            file: destination.path, recordSHA256: record.digest, snapshot: side.snapshot,
            loadGeneration: reading?.loadGeneration, observationAgeMilliseconds: reading?.observationAgeMilliseconds,
            observedPlaying: reading?.observedPlaying
        )
    }
    let metadata = CaptureMetadata(
        sequence: result.timing.sequence, sessionId: result.timing.sessionId,
        publishedMonotonicMs: result.timing.published, replayMonotonicMs: result.now,
        health: result.readout.health, panels: panels
    )
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let json = try XCTUnwrap(String(data: encoder.encode(metadata), encoding: .utf8))
    print("RIG_PANEL_CAPTURE \(json)")
}
