@testable import DJRig
import Foundation
import XCTest

final class RigFeedDiagnosticsTests: XCTestCase {
    func testAcceptedFramesAndReconnectUseLocalSessionOrdinals() throws {
        var feed = Feed()
        feed.open(at: 1000)
        XCTAssertFalse(try feed.receive(rigDeck(1, at: 1000), at: 1000))
        XCTAssertFalse(try feed.receive(rigSource(2, at: 1005), at: 1000))
        XCTAssertTrue(try feed.receive(rigSource(10, at: 1000), at: 1000))
        XCTAssertFalse(try feed.receive(rigSource(10, at: 1000), at: 1001))
        XCTAssertTrue(try feed.receive(rigDeck(11, at: 1001), at: 1001))
        XCTAssertFalse(try feed.receive(rigDeck(11, at: 1001), at: 1002))
        XCTAssertFalse(try feed.receive(
            rigDeck(12, at: 1002, with: ["session_id": otherRigSession]), at: 1002
        ))
        feed.diagnostics.connection(.disconnected)
        feed.open(at: 2000)
        XCTAssertTrue(try feed.receive(rigSource(13, at: 1000), at: 2000))
        XCTAssertTrue(try feed.receive(rigSource(1, at: 2001, session: otherRigSession), at: 2001))
        XCTAssertTrue(try feed.receive(
            rigDeck(2, at: 2002, with: ["session_id": otherRigSession]), at: 2002
        ))
        feed.diagnostics.connection(.stopped)

        XCTAssertEqual(feed.events.values, [
            .connection(.upgraded, session: nil),
            .firstSource(session: 1, sequence: 10, state: .receiving, transport: .under250, age: .under250),
            .firstDeck(session: 1, deck: 3, sequence: 11, state: .playing, transport: .under250, age: .under250),
            .connection(.disconnected, session: 1),
            .connection(.upgraded, session: nil),
            .firstSource(session: 1, sequence: 13, state: .receiving, transport: .expired, age: .expired),
            .firstSource(session: 2, sequence: 1, state: .receiving, transport: .under250, age: .under250),
            .firstDeck(session: 2, deck: 3, sequence: 2, state: .playing, transport: .under250, age: .under250),
            .connection(.stopped, session: 2)
        ])
        let log = feed.events.values.map(\.line).joined(separator: "\n")
        XCTAssertFalse(log.contains(rigSession))
        XCTAssertFalse(log.contains(otherRigSession))
        XCTAssertFalse(log.contains("Fixture"))
        XCTAssertFalse(log.contains("Artist"))
    }

    func testSamplesSeparateStaleDeckFromFreshNeighborAndUnknownFromUnverified() throws {
        var feed = Feed()
        feed.open(at: 1000)
        _ = try feed.receive(rigSource(1, at: 1000), at: 1000)
        _ = try feed.receive(rigDeck(2, at: 1000, deck: 1), at: 1000)
        _ = try feed.receive(rigDeck(3, at: 1000, deck: 2), at: 1000)
        _ = try feed.receive(rigDeck(4, at: 1000, deck: 3, with: ["state": "unknown"]), at: 1000)
        feed.sample(at: 1000)
        feed.events.values.removeAll()

        // While A and C go silent, B keeps the source live. The second band alone isn't spammed.
        _ = try feed.receive(rigDeck(5, at: 1200, deck: 2), at: 1200)
        feed.sample(at: 1300)
        feed.sample(at: 1600)
        _ = try feed.receive(rigDeck(6, at: 2000, deck: 2), at: 2000)
        feed.sample(at: 2000)
        XCTAssertEqual(feed.events.values, [
            readout(deck: 1, sequence: 2, snapshot: .stale, reading: .unavailable, age: .expired),
            readout(deck: 3, sequence: 4, snapshot: .stale, reading: .unavailable, age: .expired)
        ])
        feed.events.values.removeAll()

        _ = try feed.receive(rigDeck(7, at: 3000, deck: 1, with: ["state": "unknown"]), at: 3000)
        _ = try feed.receive(rigDeck(8, at: 3000, deck: 2), at: 3000)
        feed.sample(at: 3000)
        for sequence in UInt64(9) ... 20 {
            _ = try feed.receive(rigDeck(sequence, at: 3100, deck: 2), at: 3100)
            feed.sample(at: 3100)
        }
        _ = try feed.receive(rigDeck(21, at: 4000, deck: 1), at: 4000)
        _ = try feed.receive(rigDeck(22, at: 4000, deck: 2), at: 4000)
        feed.sample(at: 4000)
        XCTAssertEqual(feed.events.values, [
            readout(deck: 1, sequence: 7, snapshot: .unknown, reading: .unknown, age: .under250),
            readout(deck: 1, sequence: 21, snapshot: .verified, reading: .verified, age: .under250)
        ])
    }

    func testRepeatedUpgradeFailuresDoNotFillRunLog() {
        let events = Events()
        var diagnostics = RigFeedDiagnostics { events.values.append($0) }
        for _ in 0 ..< 100 {
            diagnostics.connection(.upgradeFailed)
        }
        diagnostics.connection(.upgraded)
        diagnostics.connection(.incompatible)
        diagnostics.connection(.incompatible)
        diagnostics.connection(.disconnected)
        XCTAssertEqual(events.values, [
            .connection(.upgradeFailed, session: nil), .connection(.upgraded, session: nil),
            .connection(.incompatible, session: nil), .connection(.disconnected, session: nil)
        ])
    }

    private func readout(
        deck: Int, sequence: UInt64, snapshot: RigFeedDiagnostics.Evidence,
        reading: RigFeedDiagnostics.Evidence, age: RigFeedDiagnostics.AgeBand
    ) -> RigFeedDiagnostics.Event {
        .deckReadout(session: 1, deck: deck, sequence: sequence, projection: .init(
            snapshot: snapshot, freshReading: reading, age: age
        ))
    }

    private final class Events {
        var values: [RigFeedDiagnostics.Event] = []
    }

    private struct Feed {
        let events: Events
        var diagnostics: RigFeedDiagnostics
        private var state = RigFeedState()
        private let decoder = HubFrame.makeDecoder()

        init() {
            let events = Events()
            self.events = events
            diagnostics = RigFeedDiagnostics { events.values.append($0) }
        }

        mutating func open(at now: Double) {
            diagnostics.connection(.upgraded)
            state = RigFeedState(phase: .open, requestedAt: now, openedAt: now)
        }

        mutating func receive(_ json: [String: Any], at now: Double) throws -> Bool {
            let frame = try decoder.decode(HubFrame.self, from: JSONSerialization.data(withJSONObject: json))
            guard state.receive(frame, at: now) else { return false }
            diagnostics.accepted(frame, at: now)
            return true
        }

        mutating func sample(at now: Double) {
            diagnostics.sample(state.snapshot(at: now), at: now)
        }
    }
}
