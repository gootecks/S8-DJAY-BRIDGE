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
            XCTAssertEqual(record.bytes, expected)
        }
        // The browser page must differ from the same deck's deck page, or the page input was ignored.
        let deckAgain = try capture((left: left, right: RigPageInput(page: .deck, deck: DeckSnapshot(deck: 4))))
        XCTAssertNotEqual(records[.right]?.digest, deckAgain[.right]?.digest)
        XCTAssertEqual(records[.left]?.digest, deckAgain[.left]?.digest)
    }

    @MainActor
    func testDeckAndBrowseKeepPartnerTimingAndDistinguishUnavailableFromEmpty() {
        let workspace = RigWorkspace(defaults: makeWorkspaceDefaults(for: self))
        let live = DeckSnapshot(deck: 3, remaining: 15, playing: true)
        let stale = DeckSnapshot(deck: 4, notice: "Deck telemetry stale")
        let empty = DeckSnapshot(deck: 4, notice: "No track loaded")
        let decks = [3: live, 4: stale]
        let left = workspace.input(.left, decks: decks, page: .deck)
        XCTAssertEqual(left.partner, live)
        XCTAssertNil(left.physicalPartner)
        XCTAssertEqual(workspace.input(.right, decks: decks, page: .browser).partner, stale)
        XCTAssertEqual(workspace.input(.right, decks: [4: empty], page: .deck).partner, empty)
        XCTAssertNil(workspace.input(.right, decks: [4: DeckSnapshot(deck: 4)], page: .deck).partner)
        XCTAssertEqual(
            workspace.input(.right, decks: [:], page: .deck).partner,
            DeckSnapshot(deck: 4, notice: "No live deck data")
        )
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
        let workspace = RigWorkspace(defaults: makeWorkspaceDefaults(for: self))
        let decks = result.readout.decks
        let coach = workspace.input(.left, decks: decks, page: .coach)
        let requests = RigPageInput(
            page: .requests, deck: pair.right,
            list: RigList(source: "Requests", rows: [], selection: nil, message: "No requests")
        )
        let pages = try capture((left: coach, right: requests))
        for (side, name) in [(PanelSide.left, "coach"), (.right, "requests")] {
            let record = try XCTUnwrap(pages[side])
            XCTAssertTrue(record.bitmap.writePNG(to: folder.appendingPathComponent("\(name).png")))
        }
        // Render the second layer from the same replay sample, not another time or a fabricated track.
        workspace.physical(3, on: .left)
        workspace.physical(4, on: .right)
        let secondLayer = try captureWorkspace(workspace, decks: decks)
        for (side, name) in [(PanelSide.left, "left-c"), (.right, "right-d")] {
            try saveRecord(XCTUnwrap(secondLayer[side]), named: name, to: folder)
        }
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
        case .tagAck, .ignored: continue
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

struct CapturedRecord {
    let bytes: Data
    let bitmap: Bitmap

    var digest: String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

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
        self.bytes = bytes
    }
}

private extension RigDeckPair {
    var pages: (left: RigPageInput, right: RigPageInput) {
        (RigPageInput(page: .deck, deck: left), RigPageInput(page: .deck, deck: right))
    }
}

func capture(_ pair: (left: RigPageInput, right: RigPageInput)) throws -> [PanelSide: CapturedRecord] {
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

@MainActor
func captureWorkspace(_ workspace: RigWorkspace, decks: [Int: DeckSnapshot]) throws -> [PanelSide: CapturedRecord] {
    try capture((workspace.input(.left, decks: decks), workspace.input(.right, decks: decks)))
}

private func readPipe(_ reader: FileHandle, upTo limit: Int) throws -> Data {
    let descriptor = reader.fileDescriptor
    let deadline = DispatchTime.now() + .seconds(5)
    var data = Data(count: limit)
    let received = try data.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) in
        guard limit > 0 else { return 0 }
        let baseAddress = try XCTUnwrap(buffer.baseAddress)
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
            let count = read(descriptor, baseAddress.advanced(by: offset), limit - offset)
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

@discardableResult
private func saveRecord(_ record: CapturedRecord, named name: String, to folder: URL) throws -> URL {
    let destination = folder.appendingPathComponent("\(name).png")
    guard record.bitmap.writePNG(to: destination) else {
        throw CaptureFailure("Could not write \(destination.path)")
    }
    try record.bytes.write(to: folder.appendingPathComponent("\(name).s8fr"))
    return destination
}

private func save(_ records: [PanelSide: CapturedRecord], from result: ReplayResult, to folder: URL) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let sides: [(side: PanelSide, snapshot: DeckSnapshot)] = [
        (.left, result.pair.left), (.right, result.pair.right)
    ]
    let panels = try sides.map { side in
        let record = try XCTUnwrap(records[side.side])
        let destination = try saveRecord(record, named: side.side == .left ? "left" : "right", to: folder)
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
