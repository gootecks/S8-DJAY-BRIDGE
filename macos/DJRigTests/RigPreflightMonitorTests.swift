@testable import DJRig
import Foundation
import XCTest

@MainActor
class RigPreflightTestCase: XCTestCase {
    @MainActor
    final class FakeMIDI: RigMIDIBackend {
        var onSetupChange: (@MainActor () -> Void)?
        var available: [RigMIDISource] = []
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

@MainActor
final class RigPreflightMonitorTests: RigPreflightTestCase {
    func testPresentButSilentLaunchpadWarnsUntilARealEventArrives() {
        let midi = FakeMIDI()
        let clock = Clock()
        midi.available = [pad]
        let monitor = make(midi, clock)
        monitor.start()
        XCTAssertTrue(monitor.select(.launchpad, source: pad))
        XCTAssertEqual(status(monitor, "launchpad"), .pending)
        clock.advance(11)
        monitor.tick()
        XCTAssertEqual(status(monitor, "launchpad"), .warning)
        XCTAssertNotEqual(monitor.level, .ready)

        var received: [String] = []
        monitor.onRoleInput = { received.append("\($0.rawValue):\($1)=\($2)") }
        midi.press(10, 64, 100)
        midi.press(10, 64, 0)
        XCTAssertEqual(received, ["launchpad:midi.1.note.64=100", "launchpad:midi.1.note.64=0"])
        XCTAssertEqual(status(monitor, "launchpad"), .ready)
    }

    func testPartialConnectivityThenCompleteRemovalKeepsAssignmentsAndNeverCrashes() {
        let midi = FakeMIDI()
        let clock = Clock()
        midi.available = [pad, daw]
        let monitor = make(midi, clock)
        monitor.start()
        monitor.select(.launchpad, source: pad)
        monitor.select(.daw, source: daw)
        monitor.observeService(live: true)
        midi.press(20)
        midi.press(10)
        XCTAssertEqual(monitor.level, .ready)

        midi.setSources([daw])
        XCTAssertEqual(status(monitor, "launchpad"), .warning)
        XCTAssertEqual(monitor.level, .partial)
        XCTAssertEqual(monitor.selections[.launchpad]?.name, pad.name, "selection survives removal")

        midi.setSources([])
        monitor.observeService(live: false)
        XCTAssertEqual(monitor.level, .down)
        XCTAssertTrue(midi.live.isEmpty)
    }

    func testReturnedEndpointMustProveItselfAgainAndOldCallbacksAreIgnored() {
        let midi = FakeMIDI()
        let clock = Clock()
        midi.available = [pad]
        let monitor = make(midi, clock)
        monitor.start()
        monitor.select(.launchpad, source: pad)
        midi.press(10)
        let first = midi.everConnected[0].handler
        midi.setSources([])
        midi.setSources([pad])
        XCTAssertEqual(status(monitor, "launchpad"), .pending)
        XCTAssertTrue(monitor.items.first { $0.id == "launchpad" }?.detail.contains("is back") == true)

        var count = 0
        monitor.onRoleInput = { _, _, _ in count += 1 }
        first(RigMIDIMessage(kind: .note, channel: 1, number: 1, value: 1))
        XCTAssertEqual(count, 0, "a callback from the previous connection is dropped")
        XCTAssertEqual(status(monitor, "launchpad"), .pending)
        midi.press(10)
        XCTAssertEqual(count, 1)
        XCTAssertEqual(status(monitor, "launchpad"), .ready)
    }

    func testStopDisconnectsEverythingAndDropsLateCallbacks() {
        let midi = FakeMIDI()
        midi.available = [pad]
        let monitor = make(midi, Clock())
        monitor.start()
        monitor.select(.launchpad, source: pad)
        let late = midi.everConnected[0].handler
        var count = 0
        var departures: [RigEndpointRole] = []
        monitor.onRoleInput = { _, _, _ in count += 1 }
        monitor.onDeparture = { departures.append($0) }
        monitor.stop()
        XCTAssertEqual(departures, [.launchpad])
        late(RigMIDIMessage(kind: .note, channel: 1, number: 1, value: 1))
        XCTAssertEqual(count, 0)
        XCTAssertNil(midi.onSetupChange)
        XCTAssertTrue(midi.live.isEmpty)
        XCTAssertFalse(monitor.send("midi.1.note.1", value: 1), "output is closed after stop")
    }

    func testLockBlocksSelectionAndRecoveryButNotInputAndDefersWrites() throws {
        let midi = FakeMIDI()
        midi.available = [pad, daw]
        let monitor = make(midi, Clock())
        monitor.start()
        monitor.select(.launchpad, source: pad)
        let file = directory.appendingPathComponent("preflight.json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        try FileManager.default.removeItem(at: file)

        monitor.lock()
        XCTAssertFalse(monitor.select(.daw, source: daw))
        XCTAssertNil(monitor.selections[.daw])
        monitor.restart()
        XCTAssertTrue(midi.started, "restart is refused, so the client keeps running")
        var count = 0
        monitor.onRoleInput = { _, _, _ in count += 1 }
        midi.press(10)
        XCTAssertEqual(count, 1, "working controls keep flowing while locked")
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path), "no writes while locked")

        monitor.unlock()
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertTrue(monitor.select(.daw, source: daw))
    }

    func testRefusesReservedAndDuplicateEndpoints() {
        let midi = FakeMIDI()
        let reserved = RigMIDISource(id: 5, name: "Traktor Kontrol S8", isOnline: true)
        midi.available = [pad, reserved]
        let monitor = make(midi, Clock())
        monitor.start()
        XCTAssertFalse(monitor.select(.daw, source: reserved))
        XCTAssertTrue(monitor.select(.launchpad, source: pad))
        XCTAssertFalse(monitor.select(.daw, source: pad))
        XCTAssertFalse(midi.live.keys.contains(5))
    }

    func testDepartureFiresOnRemovalAndOnRestartWhileBackendIsLive() {
        let midi = FakeMIDI()
        midi.available = [pad, daw]
        let monitor = make(midi, Clock())
        monitor.start()
        monitor.select(.launchpad, source: pad)
        monitor.select(.daw, source: daw)
        var departures: [RigEndpointRole] = []
        monitor.onDeparture = { departures.append($0) }
        midi.setSources([daw])
        XCTAssertEqual(departures, [.launchpad])
        monitor.restart()
        XCTAssertEqual(departures, [.launchpad, .daw])
    }

    func testSameNameTwinsAreNeverGuessedAndExactIDWins() {
        let midi = FakeMIDI()
        let twinA = RigMIDISource(id: 31, name: "IAC Bus 1", isOnline: true)
        let twinB = RigMIDISource(id: 32, name: "IAC Bus 1", isOnline: true)
        midi.available = [twinA, twinB]
        let monitor = make(midi, Clock())
        monitor.start()
        XCTAssertTrue(monitor.select(.daw, source: twinB))
        XCTAssertEqual(Set(midi.live.keys), [32], "exact ID selects the right twin")

        midi.setSources([twinA, RigMIDISource(id: 33, name: "IAC Bus 1", isOnline: true)])
        XCTAssertTrue(midi.live.isEmpty, "ID gone and two same-name candidates: no guess")
        midi.setSources([RigMIDISource(id: 34, name: "IAC Bus 1", isOnline: true)])
        XCTAssertEqual(Set(midi.live.keys), [34], "a single same-name candidate may replace a changed ID")
    }

    func testOneSourceIsNeverAttachedToTwoRoles() {
        let midi = FakeMIDI()
        midi.available = [daw]
        let monitor = make(midi, Clock())
        monitor.start()
        XCTAssertTrue(monitor.select(.daw, source: daw))
        XCTAssertFalse(monitor.select(.launchpad, source: daw))
        XCTAssertEqual(midi.everConnected.count, 1)
    }

    func testServiceGoesStaleWhenReportsStop() {
        let clock = Clock()
        let monitor = make(FakeMIDI(), clock)
        XCTAssertEqual(status(monitor, "service"), .pending)
        monitor.observeService(live: true)
        XCTAssertEqual(status(monitor, "service"), .ready)
        clock.advance(9)
        monitor.start()
        monitor.tick()
        XCTAssertEqual(status(monitor, "service"), .warning)
        XCTAssertTrue(monitor.items.last?.detail.contains("stopped updating") == true)
        monitor.observeService(live: false)
        XCTAssertTrue(monitor.items.last?.detail.contains("No fresh") == true)
    }

    func testSendUsesOnlyTheVirtualOutputAndRejectsBadInput() {
        let midi = FakeMIDI()
        let monitor = make(midi, Clock())
        XCTAssertFalse(monitor.send("midi.1.note.1", value: 1), "not started")
        monitor.start()
        XCTAssertTrue(monitor.send("midi.2.note.36", value: 127))
        XCTAssertTrue(monitor.send("midi.2.note.36", value: 0))
        XCTAssertFalse(monitor.send("left.button.1", value: 1))
        XCTAssertFalse(monitor.send("midi.1.cc.1", value: 200))
        XCTAssertEqual(midi.sent, [[0x91, 36, 127], [0x81, 36, 0]])
    }

    func testSelectionsAndLastWorkingPersistAndRestore() {
        let midi = FakeMIDI()
        midi.available = [pad]
        let monitor = make(midi, Clock())
        monitor.start()
        monitor.select(.launchpad, source: pad)
        midi.press(10)
        monitor.select(.launchpad, source: nil)
        XCTAssertNil(monitor.selections[.launchpad])

        let reloaded = make(midi, Clock())
        XCTAssertNil(reloaded.selections[.launchpad])
        XCTAssertTrue(reloaded.restoreLastWorking())
        XCTAssertEqual(reloaded.selections[.launchpad]?.name, pad.name)
    }

    func testRecoveredSourceIsReservedForItsRoleAndOnlyRealInputUpdatesLastWorking() {
        let midi = FakeMIDI()
        let monitor = make(midi, Clock())
        let store = RigPreflightStore(url: directory.appendingPathComponent("preflight.json"))
        let returned = RigMIDISource(id: 30, name: pad.name, isOnline: true)
        midi.available = [pad]
        monitor.start()
        defer { monitor.stop() }
        XCTAssertTrue(monitor.select(.launchpad, source: pad))
        midi.press(pad.id)

        midi.setSources([returned, daw])
        XCTAssertEqual(monitor.selectedID(for: .launchpad), returned.id)
        XCTAssertFalse(monitor.candidates(for: .daw).contains(returned))
        XCTAssertFalse(monitor.select(.daw, source: returned))
        XCTAssertEqual(store.load().lastWorking["launchpad"]?.id, pad.id)
        midi.press(returned.id)
        XCTAssertEqual(store.load().lastWorking["launchpad"]?.id, returned.id)

        XCTAssertTrue(monitor.select(.launchpad, source: daw))
        XCTAssertTrue(monitor.restoreLastWorking())
        XCTAssertEqual(monitor.selections[.launchpad]?.id, returned.id)

        XCTAssertTrue(monitor.select(.launchpad, source: nil))
        XCTAssertTrue(monitor.select(.daw, source: returned))
        midi.press(returned.id)
        XCTAssertNil(store.load().lastWorking["launchpad"])
        XCTAssertEqual(store.load().lastWorking["daw"]?.id, returned.id)
    }

    func testStartFailureIsReportedWithoutPretendingToBeReady() {
        let midi = FakeMIDI()
        midi.failStart = true
        let monitor = make(midi, Clock())
        monitor.start()
        XCTAssertEqual(monitor.notice, "no midi")
        XCTAssertFalse(monitor.send("midi.1.note.1", value: 1))
    }
}
