@testable import DJRig
import Foundation
import XCTest

@MainActor
class RigPreflightTestCase: XCTestCase {
    @MainActor
    final class FakeMIDI: RigMIDIBackend {
        var onSetupChange: (@MainActor () -> Void)?
        var available: [RigMIDISource] = []
        var refused: Set<Int32> = []
        var live: [Int32: @MainActor (RigMIDIMessage) -> Void] = [:]
        var everConnected: [(id: Int32, handler: @MainActor (RigMIDIMessage) -> Void)] = []
        var sent: [[UInt8]] = []
        var started = false
        var failStart = false

        func start() throws {
            if failStart {
                throw RigHardwareError("no midi")
            }
            started = true
        }

        func stop() {
            live = [:]
            started = false
        }

        func sources() -> [RigMIDISource] {
            available
        }

        func connect(_ source: Int32, handler: @escaping @MainActor (RigMIDIMessage) -> Void) -> Bool {
            guard !refused.contains(source) else { return false }
            live[source] = handler
            everConnected.append((source, handler))
            return true
        }

        func disconnect(_ source: Int32) {
            live[source] = nil
        }

        func send(_ bytes: [UInt8]) -> Bool {
            guard started else { return false }
            sent.append(bytes)
            return true
        }

        func setSources(_ sources: [RigMIDISource]) {
            available = sources
            onSetupChange?()
        }

        func press(_ source: Int32, _ number: Int = 64, _ value: Int = 100) {
            live[source]?(RigMIDIMessage(kind: .note, channel: 1, number: number, value: value))
        }
    }

    final class Clock {
        var date = Date(timeIntervalSince1970: 1000)

        func advance(_ seconds: TimeInterval) {
            date = date.addingTimeInterval(seconds)
        }
    }

    let pad = RigMIDISource(id: 10, name: "Launchpad X MIDI Out", isOnline: true)
    let daw = RigMIDISource(id: 20, name: "IAC Bus 1", isOnline: true)
    private(set) var directory: URL!

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    func make(_ midi: FakeMIDI, _ clock: Clock) -> RigPreflightMonitor {
        let store = RigPreflightStore(url: directory.appendingPathComponent("preflight.json"))
        return RigPreflightMonitor(backend: midi, store: store, now: { clock.date })
    }

    func status(_ monitor: RigPreflightMonitor, _ id: String) -> RigPreflightStatus? {
        monitor.items.first { $0.id == id }?.status
    }
}
