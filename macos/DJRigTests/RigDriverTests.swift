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
        try driver.launch(layout: "default", onLine: { line in
            switch line {
            case "blocked": blocked.fulfill()
            case "latest": latest.fulfill()
            case "changed": changed.fulfill()
            default: break
            }
        }, onExit: { exits.append($0) })

        let first = DeckSnapshot(deck: 1, title: "First")
        driver.present(left: first, right: DeckSnapshot(deck: 2, title: "Obsolete"))
        await fulfillment(of: [blocked], timeout: 3)
        driver.present(left: DeckSnapshot(deck: 1, title: "Skip me"), right: DeckSnapshot(deck: 2))
        let lastLeft = DeckSnapshot(deck: 1, title: "Left")
        let lastRight = DeckSnapshot(deck: 2, title: "Right")
        driver.present(left: lastLeft, right: lastRight)
        try fixture.release()
        await fulfillment(of: [latest], timeout: 3)
        let changedRight = DeckSnapshot(deck: 2, title: "Next")
        driver.present(left: DeckSnapshot(deck: 1, capturedAt: "later", title: "Left"), right: changedRight)
        await fulfillment(of: [changed], timeout: 3)
        await driver.stop()

        XCTAssertEqual(exits, [0])
        let frames: [(PanelSide, DeckSnapshot)] = [
            (.left, first), (.right, lastRight), (.left, lastLeft), (.right, changedRight)
        ]
        try assertFrames(fixture.capture, frames)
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
        try driver.launch(layout: "evan", onLine: { line in
            if line == "ready" {
                ready.fulfill()
            }
            if line.hasPrefix("S8_SCREEN_STATUS failed panel input:") {
                failure.fulfill()
            }
        }, onExit: { exits.append($0) })
        await fulfillment(of: [ready], timeout: 3)
        driver.present(left: DeckSnapshot(deck: 1), right: DeckSnapshot(deck: 2))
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
        try driver.launch(layout: "default", onLine: { lines.append($0) }, onExit: {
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

    private func assertFrames(_ file: URL, _ frames: [(PanelSide, DeckSnapshot)]) throws {
        let recorded = try Data(contentsOf: file)
        XCTAssertEqual(recorded.count, frames.count * S8Record.size)
        for (index, frame) in frames.enumerated() {
            let offset = index * S8Record.size
            guard recorded.count >= offset + S8Record.size else { return }
            let record = recorded[offset ..< offset + S8Record.size]
            let header: [UInt8] = [0x53, 0x38, 0x46, 0x52, frame.0.rawValue, 0, 0, 0, 0, 0xFC, 3, 0]
            XCTAssertEqual(Array(record.prefix(12)), header)
            let expected = try XCTUnwrap(S8Record.make(panel: frame.0, bitmap: DeckPanelRenderer.render(frame.1)))
            XCTAssertTrue(record.elementsEqual(expected), "Wrong rendered RGB565 bytes in panel record \(index)")
        }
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
