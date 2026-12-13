@testable import DJRig
import Network
import XCTest

final class RigLoopbackTests: XCTestCase {
    func testLoopbackDiscardsDelayedDataAndExpiresSilentSocket() throws {
        let listenerReady = expectation(description: "loopback listener ready")
        let connected = expectation(description: "loopback handshake complete")
        let server = try RigLoopback { index in
            if index == 0 {
                connected.fulfill()
            }
        }
        server.start { listenerReady.fulfill() }
        defer { server.stop() }
        wait(for: [listenerReady], timeout: 3)
        let feed = try RigFeed(port: XCTUnwrap(server.port))
        feed.start()
        defer { feed.stop() }
        wait(for: [connected], timeout: 3)
        awaitRigReadout(feed, "connected socket without frames") { $0.health == "No telemetry" }

        let now = RigMonotonicClock.now()
        try server.send([
            rigSource(1, at: now - 550),
            rigDeck(2, at: now - 500, elapsed: 11),
            rigDeck(3, at: now, deck: 4, elapsed: 8)
        ], to: 0)
        awaitRigReadout(feed, "fresh right frame after a delayed left frame") {
            $0.health == "Live" && $0.decks[4]?.elapsed == 8 && $0.decks[3]?.elapsed == nil
        }
        try server.send([rigDeck(4, at: RigMonotonicClock.now(), elapsed: 12)], to: 0)
        awaitRigReadout(feed, "fresh left frame") { $0.decks[3]?.elapsed == 12 }
        awaitRigReadout(feed, "silent peer loses freshness without closing the socket") {
            $0.health == "No telemetry" && $0.source?.sessionId == rigSession
                && $0.decks[3]?.notice == "Deck telemetry stale" && $0.decks[3]?.title == nil
                && $0.decks[4]?.notice == "Deck telemetry stale" && $0.decks[4]?.elapsed == nil
        }
        try server.send([rigDeck(5, at: RigMonotonicClock.now(), elapsed: 14)], to: 0)
        awaitRigReadout(feed, "same connection resumes with only fresh observations") {
            $0.decks[3]?.elapsed == 14 && $0.decks[4]?.elapsed == nil
        }
    }

    func testLoopbackReconnectsWithoutOldDecksAndQuarantinesIncompatibleSocket() throws {
        let listenerReady = expectation(description: "loopback listener ready")
        let first = expectation(description: "first loopback handshake")
        let second = expectation(description: "second loopback handshake")
        let server = try RigLoopback { index in
            if index == 0 {
                first.fulfill()
            }
            if index == 1 {
                second.fulfill()
            }
        }
        server.start { listenerReady.fulfill() }
        defer { server.stop() }
        wait(for: [listenerReady], timeout: 3)
        let feed = try RigFeed(port: XCTUnwrap(server.port))
        feed.start()
        defer { feed.stop() }
        wait(for: [first], timeout: 3)
        let now = RigMonotonicClock.now()
        try server.send([rigSource(1, at: now), rigDeck(2, at: now, deck: 4)], to: 0)
        awaitRigReadout(feed, "first session deck data") { $0.decks[4]?.elapsed == 7 }
        server.disconnectFirst()
        wait(for: [second], timeout: 3)
        awaitRigReadout(feed, "reconnected socket has no old session") {
            $0.health == "No telemetry" && $0.source == nil && $0.deckReadings.isEmpty
        }
        let later = RigMonotonicClock.now()
        try server.send([
            rigSource(1, at: later, session: otherRigSession),
            rigDeck(2, at: later, elapsed: 18, with: ["session_id": otherRigSession])
        ], to: 1)
        awaitRigReadout(feed, "fresh deck in a new session") {
            $0.source?.sessionId == otherRigSession && $0.decks[3]?.elapsed == 18 && $0.decks[4]?.elapsed == nil
        }
        try server.send([["schema": "deck-state/1"]], to: 1)
        awaitRigReadout(feed, "incompatible feed clears deck data") {
            $0.health == "Incompatible deck-state feed" && $0.decks[3]?.elapsed == nil
        }
        feed.stop()
        XCTAssertEqual(feed.snapshot().health, "Offline")
        XCTAssertNil(feed.snapshot().decks[3]?.elapsed)
    }
}

private final class RigLoopback: @unchecked Sendable {
    private let queue = DispatchQueue(label: "test.dj-rig.websocket")
    private let listener: NWListener
    private let connected: @Sendable (Int) -> Void
    private var peers: [NWConnection] = []

    var port: UInt16? {
        listener.port?.rawValue
    }

    init(connected: @escaping @Sendable (Int) -> Void) throws {
        self.connected = connected
        let options = NWProtocolWebSocket.Options()
        options.autoReplyPing = true
        options.setClientRequestHandler(queue) { _, headers in
            let hasOrigin = headers.contains { $0.name.lowercased() == "origin" }
            return .init(status: hasOrigin ? .reject : .accept, subprotocol: nil)
        }
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        parameters.defaultProtocolStack.applicationProtocols.insert(options, at: 0)
        listener = try NWListener(using: parameters)
    }

    func start(ready: @escaping @Sendable () -> Void) {
        listener.stateUpdateHandler = { state in
            if case .ready = state {
                ready()
            }
        }
        listener.newConnectionHandler = { [weak self] peer in
            guard let self else { return }
            let index = peers.count
            peers.append(peer)
            peer.stateUpdateHandler = { [connected] state in
                if case .ready = state {
                    connected(index)
                }
            }
            peer.start(queue: queue)
        }
        listener.start(queue: queue)
    }

    func send(_ frames: [[String: Any]], to index: Int) throws {
        try queue.sync {
            let peer = try XCTUnwrap(peers.indices.contains(index) ? peers[index] : nil)
            for frame in frames {
                let payload = try JSONSerialization.data(withJSONObject: frame)
                let context = NWConnection.ContentContext(
                    identifier: "deck-state/2", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)]
                )
                peer.send(content: payload, contentContext: context, isComplete: true, completion: .contentProcessed {
                    XCTAssertNil($0)
                })
            }
        }
    }

    func disconnectFirst() {
        queue.sync { peers.first?.cancel() }
    }

    func stop() {
        listener.cancel()
        queue.sync { peers.forEach { $0.cancel() } }
    }
}

private func awaitRigReadout(
    _ feed: RigFeed, _ description: String, matches: @escaping @Sendable (RigReadout) -> Bool
) {
    let observed = XCTestExpectation(description: description)
    let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "test.dj-rig.observation"))
    timer.schedule(deadline: .now(), repeating: .milliseconds(10))
    timer.setEventHandler {
        guard matches(feed.snapshot()) else { return }
        timer.cancel()
        observed.fulfill()
    }
    timer.resume()
    defer { timer.cancel() }
    XCTAssertEqual(XCTWaiter.wait(for: [observed], timeout: 3), .completed, description)
}
