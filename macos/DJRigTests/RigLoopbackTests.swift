@testable import DJRig
import Network
import XCTest

final class RigLoopbackTests: XCTestCase {
    func testMixTagOnlyConfirmsMatchingAcknowledgementOnce() throws {
        let listenerReady = expectation(description: "tag loopback listener ready")
        let connected = expectation(description: "tag loopback handshake complete")
        let server = try RigLoopback { _ in connected.fulfill() }
        server.start { listenerReady.fulfill() }
        defer { server.stop() }
        wait(for: [listenerReady], timeout: 3)
        let feed = try RigFeed(port: XCTUnwrap(server.port))
        feed.requestMixTag { _ in XCTFail("An offline MIC 2 press must not be retried") }
        feed.start()
        defer { feed.stop() }
        wait(for: [connected], timeout: 3)

        try server.send([rigSource(1, at: RigMonotonicClock.now())], to: 0)
        awaitRigReadout(feed, "tag peer establishes v2 session") { $0.source?.sessionId == rigSession }
        let confirmed = expectation(description: "only the matching stored tag is confirmed")
        confirmed.assertForOverFulfill = true
        try server.receiveTag(from: 0) { requestID in
            let now = RigMonotonicClock.now()
            func ack(_ sequence: Int, _ tagID: Int, _ id: String, session: String = rigSession) -> [String: Any] {
                [
                    "schema": "deck-state/2", "type": "tag_ack", "session_id": session, "sequence": sequence,
                    "published_monotonic_ms": now, "published_at": 10.0, "at": 9.0,
                    "request_id": id, "tag_id": tagID
                ]
            }
            do {
                try server.send([
                    ack(2, 11, "not-the-request"),
                    ack(3, 12, requestID, session: otherRigSession),
                    ack(4, 0, requestID),
                    ack(5, 42, requestID),
                    ack(6, 99, requestID),
                    rigDeck(7, at: now, elapsed: 99)
                ], to: 0)
            } catch {
                XCTFail("Could not reply to mix tag request: \(error)")
            }
        }
        feed.requestMixTag { id in
            XCTAssertEqual(id, 42)
            confirmed.fulfill()
        }
        wait(for: [confirmed], timeout: 3)
        awaitRigReadout(feed, "frames after duplicate ACK still flow") { $0.decks[3]?.elapsed == 99 }
    }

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
        awaitRigReadout(feed, "silent peer never identifies a v2 baseline") {
            $0.health == "No deck-state/2 baseline" && $0.source == nil && $0.deckReadings.isEmpty
        }

        let now = RigMonotonicClock.now()
        try server.send([
            rigSource(1, at: now - 550),
            rigDeck(2, at: now - 500, elapsed: 11),
            rigDeck(3, at: now, deck: 4, elapsed: 8, with: ["playing_source": "inferred"])
        ], to: 0)
        awaitRigReadout(feed, "fresh estimated right frame after a delayed left frame") {
            $0.hasLiveDeckData && $0.decks[4]?.elapsed == 8 && $0.decks[3]?.elapsed == nil
                && $0.decks[4]?.playbackInferred == true && $0.deckReadings[4]?.observedPlaying == nil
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
        try server.send([rigSource(1, at: now), rigDeck(2, at: now, deck: 4, with: ["load_generation": 9])], to: 0)
        awaitRigReadout(feed, "first session deck data") { $0.decks[4]?.elapsed == 7 }
        server.disconnectFirst()
        wait(for: [second], timeout: 3)
        awaitRigReadout(feed, "reconnected socket has no old session") {
            let waiting = $0.health == "Awaiting deck-state/2 baseline" || $0.health == "No deck-state/2 baseline"
            return waiting && $0.source == nil && $0.deckReadings.isEmpty
        }
        try server.send([
            rigSource(1, at: now),
            rigDeck(2, at: now, deck: 4, with: ["load_generation": 9])
        ], to: 1)
        awaitRigReadout(feed, "replayed previous baseline and deck cannot restore playback") {
            $0.health == "No telemetry" && $0.source == nil && $0.deckReadings.isEmpty
                && $0.decks[4]?.elapsed == nil
        }

        try assertNewSessionResetsOrdering(server, feed: feed)
        try server.send([["schema": "deck-state/1"]], to: 1)
        awaitRigReadout(feed, "incompatible feed clears deck data") {
            $0.health == "Incompatible deck-state feed" && $0.decks[4]?.elapsed == nil
        }
        feed.stop()
        XCTAssertEqual(feed.snapshot().health, "Offline")
        XCTAssertNil(feed.snapshot().decks[4]?.elapsed)
    }

    func testStopAndImmediateRestartIgnoreCallbacksFromPreviousConnection() throws {
        let ready = expectation(description: "loopback listener ready")
        let first = expectation(description: "initial socket")
        let restarted = expectation(description: "one new socket after restarting the feed")
        let extra = expectation(description: "no second reconnect from stale callbacks")
        extra.isInverted = true
        let server = try RigLoopback { index in
            switch index {
            case 0: first.fulfill()
            case 1: restarted.fulfill()
            default: extra.fulfill()
            }
        }
        server.start { ready.fulfill() }
        defer { server.stop() }
        wait(for: [ready], timeout: 3)
        let feed = try RigFeed(port: XCTUnwrap(server.port))
        feed.start()
        defer { feed.stop() }
        wait(for: [first], timeout: 3)
        let before = RigMonotonicClock.now()
        try server.send([rigSource(1, at: before), rigDeck(2, at: before, elapsed: 22)], to: 0)
        awaitRigReadout(feed, "first session loaded") { $0.decks[3]?.elapsed == 22 }

        server.disconnectFirst()
        feed.stop()
        feed.start()
        feed.start()
        wait(for: [restarted], timeout: 3)
        let after = RigMonotonicClock.now()
        try server.send([
            rigSource(1, at: after, session: otherRigSession),
            rigDeck(2, at: after, deck: 4, elapsed: 13, with: ["session_id": otherRigSession])
        ], to: 1)
        awaitRigReadout(feed, "only replacement socket supplies data") {
            $0.source?.sessionId == otherRigSession && $0.decks[4]?.elapsed == 13 && $0.decks[3]?.title == nil
        }
        wait(for: [extra], timeout: 0.5)
        XCTAssertEqual(feed.snapshot().source?.sessionId, otherRigSession)
    }

    func testLoopbackIgnoresMalformedFramesButRejectsUnsupportedVersion() throws {
        let ready = expectation(description: "loopback listener ready")
        let connected = expectation(description: "loopback socket open")
        let server = try RigLoopback { index in
            if index == 0 {
                connected.fulfill()
            }
        }
        server.start { ready.fulfill() }
        defer { server.stop() }
        wait(for: [ready], timeout: 3)
        let feed = try RigFeed(port: XCTUnwrap(server.port))
        feed.start()
        defer { feed.stop() }
        wait(for: [connected], timeout: 3)

        let now = RigMonotonicClock.now()
        try server.send([
            ["schema": 2, "type": "source"],
            ["type": "source"],
            rigDeck(1, at: now, elapsed: 17)
        ], to: 0)
        awaitRigReadout(feed, "malformed envelopes do not establish a baseline") {
            $0.health == "No deck-state/2 baseline" && !$0.isServiceConnected && $0.decks[3]?.title == nil
        }

        let fresh = RigMonotonicClock.now()
        try server.send([rigSource(2, at: fresh), rigDeck(3, at: fresh)], to: 0)
        awaitRigReadout(feed, "valid traffic on the same socket still works") { $0.decks[3]?.elapsed == 7 }
        try server.send([["schema": "deck-state/20", "type": "source"]], to: 0)
        awaitRigReadout(feed, "explicitly unsupported version revokes the feed") {
            $0.health == "Incompatible deck-state feed" && !$0.isServiceConnected && $0.decks[3]?.title == nil
        }
    }

    func testHTTPOnFeedPortIsNotOfflineOrNoTelemetry() throws {
        let listenerReady = expectation(description: "plain HTTP listener ready")
        let server = try RigLoopback(upgrade: false) { _ in }
        server.start { listenerReady.fulfill() }
        defer { server.stop() }
        wait(for: [listenerReady], timeout: 3)
        let feed = try RigFeed(port: XCTUnwrap(server.port))
        feed.start()
        defer { feed.stop() }
        awaitRigReadout(feed, "HTTP endpoint rejected the WebSocket upgrade") {
            $0.health == "WebSocket upgrade failed" && $0.source == nil && $0.deckReadings.isEmpty
        }

        let cancelled = expectation(description: "HTTP listener closed")
        server.stop { cancelled.fulfill() }
        wait(for: [cancelled], timeout: 3)
        awaitRigReadout(feed, "endpoint no longer accepts connections") {
            $0.health == "Offline" && $0.source == nil && $0.deckReadings.isEmpty
        }
    }

    private func assertNewSessionResetsOrdering(_ server: RigLoopback, feed: RigFeed) throws {
        let later = RigMonotonicClock.now()
        try server.send([
            rigSource(1, at: later, session: otherRigSession),
            rigDeck(91, at: later, elapsed: 91),
            rigDeck(2, at: later, deck: 4, elapsed: 18, with: ["session_id": otherRigSession])
        ], to: 1)
        awaitRigReadout(feed, "new session accepts its own sequences and load generations") {
            $0.source?.sessionId == otherRigSession && $0.decks[4]?.elapsed == 18 && $0.decks[3]?.elapsed == nil
                && $0.deckReadings[4]?.loadGeneration == 1 && $0.deckReadings[4]?.observedPlaying == true
        }
    }
}

private final class RigLoopback: @unchecked Sendable {
    private let queue = DispatchQueue(label: "test.dj-rig.websocket")
    private let listener: NWListener
    private let upgrade: Bool
    private let connected: @Sendable (Int) -> Void
    private var peers: [NWConnection] = []

    var port: UInt16? {
        listener.port?.rawValue
    }

    init(upgrade: Bool = true, connected: @escaping @Sendable (Int) -> Void) throws {
        self.upgrade = upgrade
        self.connected = connected
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        if upgrade {
            let options = NWProtocolWebSocket.Options()
            options.autoReplyPing = true
            options.setClientRequestHandler(queue) { _, headers in
                let hasOrigin = headers.contains { $0.name.lowercased() == "origin" }
                XCTAssertTrue(headers.contains { $0.name.lowercased() == "x-dj-rig-coach" && $0.value == "1" })
                return .init(status: hasOrigin ? .reject : .accept, subprotocol: nil)
            }
            parameters.defaultProtocolStack.applicationProtocols.insert(options, at: 0)
        }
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
            peer.stateUpdateHandler = { [connected, upgrade, weak peer] state in
                guard case .ready = state else { return }
                if upgrade {
                    connected(index)
                } else if let peer {
                    Self.serveHTTP(on: peer)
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

    func receiveTag(from index: Int, onRequest: @escaping @Sendable (String) -> Void) throws {
        let peer = try queue.sync { try XCTUnwrap(peers.indices.contains(index) ? peers[index] : nil) }
        peer.receiveMessage { data, _, _, error in
            guard error == nil, let data,
                  let message = (try? JSONSerialization.jsonObject(with: data)) as? [String: String],
                  message.count == 3, message["schema"] == "deck-state/2", message["type"] == "tag",
                  let requestID = message["request_id"], UUID(uuidString: requestID) != nil
            else {
                XCTFail("Expected one v2 mix tag request")
                return
            }
            DispatchQueue.global().async { onRequest(requestID) }
        }
    }

    func disconnectFirst() {
        queue.sync { peers.first?.cancel() }
    }

    func stop(cancelled: (@Sendable () -> Void)? = nil) {
        queue.sync {
            if let cancelled {
                listener.stateUpdateHandler = { state in
                    if case .cancelled = state {
                        cancelled()
                    }
                }
            }
            listener.cancel()
            peers.forEach { $0.cancel() }
        }
    }

    private static func serveHTTP(on peer: NWConnection) {
        peer.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak peer] _, _, _, error in
            guard error == nil, let peer else { return }
            let response = Data("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
            peer.send(content: response, contentContext: .finalMessage, isComplete: true, completion: .idempotent)
        }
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
