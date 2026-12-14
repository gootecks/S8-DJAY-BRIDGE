import Darwin
@testable import DJRig
import Foundation
import S8Views
import XCTest

final class RigDriverTests: XCTestCase {
    @MainActor
    func testSlowReaderGetsLatestFramesAndCleanEOF() async throws {
        let fixture = try FrameFixture()
        defer { fixture.cleanUp() }
        let blocked = expectation(description: "first record reached a stalled reader")
        let latest = expectation(description: "newest records received")
        let changed = expectation(description: "changed right panel received")
        var exits: [Int32] = []
        let driver = fixture.driver()
        try driver.launch(layout: "default", browseRoute: .none, onLine: { line in
            switch line {
            case "blocked": blocked.fulfill()
            case "latest": latest.fulfill()
            case "changed": changed.fulfill()
            default: break
            }
        }, onExit: { exits.append($0) })

        let first = DeckSnapshot(deck: 1, title: "First")
        driver.present(left: deckPage(first), right: deckPage(DeckSnapshot(deck: 2, title: "Obsolete")))
        await fulfillment(of: [blocked], timeout: 3)
        driver.present(
            left: deckPage(DeckSnapshot(deck: 1, title: "Skip me")), right: deckPage(DeckSnapshot(deck: 2))
        )
        let lastLeft = DeckSnapshot(deck: 1, title: "Left")
        let lastRight = DeckSnapshot(deck: 2, title: "Right")
        driver.present(left: deckPage(lastLeft), right: deckPage(lastRight))
        try fixture.release()
        await fulfillment(of: [latest], timeout: 3)
        let changedRight = DeckSnapshot(deck: 2, title: "Next")
        driver.present(
            left: deckPage(DeckSnapshot(deck: 1, capturedAt: "later", title: "Left")), right: deckPage(changedRight)
        )
        await fulfillment(of: [changed], timeout: 3)
        await driver.stop()

        XCTAssertEqual(exits, [0])
        let frames: [(PanelSide, DeckSnapshot)] = [
            (.left, first), (.right, lastRight), (.left, lastLeft), (.right, changedRight)
        ]
        try assertFrames(fixture.capture, frames)
    }

    @MainActor
    func testSelectedDeckLoadsWriteBothPanelsThenOnlyTheChangedSide() async throws {
        let fixture = try FrameFixture()
        defer { fixture.cleanUp() }
        let initial = expectation(description: "the two selected tracks reached the child")
        let reloaded = expectation(description: "both replacement tracks reached the child")
        let changed = expectation(description: "only the right replacement reached the child")
        let driver = fixture.driverCapturingLoads()
        var exits: [Int32] = []
        try driver.launch(layout: "default", browseRoute: .none, onLine: { line in
            switch line {
            case "initial": initial.fulfill()
            case "reloaded": reloaded.fulfill()
            case "changed": changed.fulfill()
            default: break
            }
        }, onExit: { exits.append($0) })

        let feed = PanelTestFeed()
        let session = RigSession(feed: feed)
        session.start()
        var output = RigPanelOutput()
        func present() throws {
            _ = session.sample(running: true, selection: RigSelection(left: 3, right: 2))
            let pair = try XCTUnwrap(output.next(session.selectedPanelPair))
            driver.present(left: deckPage(pair.left), right: deckPage(pair.right))
        }

        try feed.receive([
            rigSource(1, at: 1000),
            rigDeck(2, at: 1000, deck: 1, with: ["title": "Not selected"]),
            rigDeck(3, at: 1000, with: ["title": "First left"]),
            rigDeck(4, at: 1000, deck: 2, with: ["title": "First right"])
        ])
        try present()
        await fulfillment(of: [initial], timeout: 3)
        try feed.receive(Self.inferredLoads)
        try present()
        await fulfillment(of: [reloaded], timeout: 3)
        try feed.receive([Self.reloadedRight])
        try present()
        await fulfillment(of: [changed], timeout: 3)
        await driver.stop()

        XCTAssertEqual(exits, [0])
        try assertFrames(fixture.capture, Self.selectedFrames)
    }

    @MainActor
    func testClosedStdinReportsFailureAndStopWaitsForEscalatedExit() async throws {
        let driver = shellDriver("""
        trap '' INT TERM
        exec 0<&-
        printf 'ready\\n'
        while :; do :; done
        """, stopGrace: 0.15)
        let ready = expectation(description: "child closed stdin")
        let failure = expectation(description: "broken pipe reported")
        var exits: [Int32] = []
        try driver.launch(layout: "evan", browseRoute: .none, onLine: { line in
            if line == "ready" {
                ready.fulfill()
            }
            if line.hasPrefix("S8_SCREEN_STATUS failed panel input:") {
                failure.fulfill()
            }
        }, onExit: { exits.append($0) })
        await fulfillment(of: [ready], timeout: 3)
        driver.present(left: deckPage(DeckSnapshot(deck: 1)), right: deckPage(DeckSnapshot(deck: 2)))
        await fulfillment(of: [failure], timeout: 3)
        async let firstStop: Void = driver.stop()
        async let secondStop: Void = driver.stop()
        _ = await (firstStop, secondStop)
        XCTAssertEqual(exits, [SIGKILL])
    }

    @MainActor
    func testSpontaneousExitDeliversBoundedStdoutAndTailStderrFirst() async throws {
        let driver = shellDriver("""
        printf 'started\\n'
        printf '%05000d\\nlast error' 0 >&2
        exit 23
        """)
        var lines: [String] = []
        var exits: [Int32] = []
        let exited = expectation(description: "unrequested child exit")
        exited.assertForOverFulfill = true
        try driver.launch(layout: "default", browseRoute: .none, onLine: { lines.append($0) }, onExit: {
            exits.append($0)
            XCTAssertTrue(lines.contains("started"))
            XCTAssertTrue(lines.contains("last error"))
            XCTAssertTrue(lines.contains(String(repeating: "0", count: 4096) + "…"))
            exited.fulfill()
        })
        await fulfillment(of: [exited], timeout: 3)
        await driver.stop()
        XCTAssertEqual(exits, [23])
    }

    @MainActor
    func testEveryLaunchPassesControlFlagsAndExplicitBrowseOwnershipToTheProcess() async throws {
        let driver = RigDriver(executable: URL(fileURLWithPath: "/bin/echo"))
        let base = "--device s8 --midi full --until-stopped --s8-layout evan --s8-leds --s8-screens-stdin"
        for (route, flag) in [(RigBrowseRoute.none, "none"), (.left, "left"), (.right, "right")] {
            var lines: [String] = []
            let exited = expectation(description: "child echoed \(flag) arguments")
            try driver.launch(layout: "evan", browseRoute: route, onLine: { lines.append($0) }, onExit: { status in
                XCTAssertEqual(status, 0)
                exited.fulfill()
            })
            await fulfillment(of: [exited], timeout: 3)
            await driver.stop()
            XCTAssertEqual(lines, ["\(base) --app-events --s8-rig-controls --s8-rig-browse \(flag)"])
        }
    }

    @MainActor
    func testControlLinesReachTheCallbackBeforeTheProcessExits() async throws {
        let driver = shellDriver("""
        printf 'S8_RIG deck left 3\\nnoise\\nS8_CONTROL screen_encoder right 2 -1\\nS8_RIG browse left 2\\n'
        printf 'S8_RIG press left down\\nS8_RIG press left up\\n'
        exec /bin/cat > /dev/null
        """)
        var lines: [String] = []
        var exits: [Int32] = []
        let received = expectation(description: "control lines arrive while child is running")
        try driver.launch(layout: "default", browseRoute: .left, onLine: { line in
            lines.append(line)
            if line == "S8_RIG press left up" {
                received.fulfill()
            }
        }, onExit: { exits.append($0) })
        await fulfillment(of: [received], timeout: 3)
        XCTAssertTrue(exits.isEmpty)
        XCTAssertEqual(lines, [
            "S8_RIG deck left 3", "noise", "S8_CONTROL screen_encoder right 2 -1",
            "S8_RIG browse left 2", "S8_RIG press left down", "S8_RIG press left up"
        ])
        await driver.stop()
        XCTAssertEqual(exits, [0])
    }

    private static let inferredLoads = [
        rigDeck(5, at: 1000, elapsed: 24, with: [
            "title": "Next left", "load_generation": 2, "playing_source": "inferred"
        ]),
        rigDeck(6, at: 1000, deck: 2, elapsed: 11, with: [
            "title": "Next right", "load_generation": 2, "state": "paused",
            "playing": false, "playing_source": "inferred"
        ])
    ]

    private static let reloadedRight = rigDeck(7, at: 1000, deck: 2, elapsed: 31.524187, with: [
        "title": "La Noche 2", "load_generation": 3, "state": "paused", "playing": false, "playing_source": "inferred"
    ])

    private static let selectedFrames: [(PanelSide, DeckSnapshot)] = [
        (.left, DeckSnapshot(deck: 3, title: "First left", artist: "Artist", elapsed: 7, duration: 300, playing: true)),
        (.right, DeckSnapshot(
            deck: 2, title: "First right", artist: "Artist", elapsed: 7, duration: 300, playing: true
        )),
        (.left, DeckSnapshot(
            deck: 3, title: "Next left", artist: "Artist", elapsed: 24, duration: 300,
            playing: true, playbackInferred: true
        )),
        (.right, DeckSnapshot(
            deck: 2, title: "Next right", artist: "Artist", elapsed: 11, duration: 300, playbackInferred: true
        )),
        (.right, DeckSnapshot(
            deck: 2, title: "La Noche 2", artist: "Artist", elapsed: 31.524187, duration: 300, playbackInferred: true
        ))
    ]

    private func assertFrames(_ file: URL, _ frames: [(PanelSide, DeckSnapshot)]) throws {
        let recorded = try Data(contentsOf: file)
        XCTAssertEqual(recorded.count, frames.count * S8Record.size)
        for (index, frame) in frames.enumerated() {
            let offset = index * S8Record.size
            guard recorded.count >= offset + S8Record.size else { return }
            let record = recorded[offset ..< offset + S8Record.size]
            let header: [UInt8] = [0x53, 0x38, 0x46, 0x52, frame.0.rawValue, 0, 0, 0, 0, 0xFC, 3, 0]
            XCTAssertEqual(Array(record.prefix(12)), header)
            let expected = try XCTUnwrap(S8Record.make(
                panel: frame.0, bitmap: RigPageRenderer.render(deckPage(frame.1))
            ))
            XCTAssertTrue(record.elementsEqual(expected), "Wrong rendered RGB565 bytes in panel record \(index)")
        }
    }
}

private func deckPage(_ snapshot: DeckSnapshot) -> RigPageInput {
    RigPageInput(page: .deck, deck: snapshot)
}

@MainActor
private final class PanelTestFeed: RigFeeding {
    private let decoder = HubFrame.makeDecoder()
    private var state = RigFeedState(phase: .open)

    func start() {}
    func stop() {}

    func receive(_ objects: [[String: Any]]) throws {
        for object in objects {
            let data = try JSONSerialization.data(withJSONObject: object)
            let frame = try decoder.decode(HubFrame.self, from: data)
            state.receive(frame, at: 1000)
        }
    }

    func snapshot() -> RigReadout {
        state.snapshot(at: 1000)
    }
}

private struct FrameFixture {
    let capture: URL
    private let directory: URL
    private let gate: URL
    private let gateHandle: FileHandle

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        capture = directory.appendingPathComponent("frames")
        gate = directory.appendingPathComponent("gate")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        do {
            guard mkfifo(gate.path, 0o600) == 0 else {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            }
            let descriptor = open(gate.path, O_RDWR | O_CLOEXEC)
            guard descriptor >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
            gateHandle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    func release() throws {
        try gateHandle.write(contentsOf: Data([0x0A]))
    }

    func cleanUp() {
        try? gateHandle.close()
        try? FileManager.default.removeItem(at: directory)
    }

    @MainActor
    func driverCapturingLoads() -> RigDriver {
        shellDriver("""
        set -e
        /usr/bin/head -c \(2 * S8Record.size) > "$1"
        printf 'initial\\n'
        /usr/bin/head -c \(2 * S8Record.size) >> "$1"
        printf 'reloaded\\n'
        /usr/bin/head -c \(S8Record.size) >> "$1"
        printf 'changed\\n'
        exec /bin/cat >> "$1"
        """, arguments: [capture.path])
    }

    @MainActor
    func driver() -> RigDriver {
        shellDriver("""
        set -e
        /bin/dd bs=1 count=1 of="$1" 2>/dev/null
        printf 'blocked\\n'
        read -r signal < "$2"
        /usr/bin/head -c \(3 * S8Record.size - 1) >> "$1"
        printf 'latest\\n'
        /usr/bin/head -c \(S8Record.size) >> "$1"
        printf 'changed\\n'
        exec /bin/cat >> "$1"
        """, arguments: [capture.path, gate.path])
    }
}

@MainActor
private func shellDriver(_ script: String, arguments: [String] = [], stopGrace: TimeInterval = 0.5) -> RigDriver {
    RigDriver(
        executable: URL(fileURLWithPath: "/bin/sh"),
        arguments: ["-c", script, "rig-driver-test"] + arguments,
        stopGrace: stopGrace
    )
}
