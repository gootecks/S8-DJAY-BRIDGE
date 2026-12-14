import Network
@testable import S8Views
import XCTest

final class LiveWaveformLoopbackTests: XCTestCase {
    func testNativeLoopbackRejectsQueuedMotionAndRecoversAfterDisconnect() throws {
        let server = try WaveformLoopback()
        let listening = expectation(description: "loopback listener ready")
        server.start(ready: { listening.fulfill() })
        defer { server.stop() }
        wait(for: [listening], timeout: 3)
        let client = try LiveWaveformClient(port: XCTUnwrap(server.port))
        client.start()
        defer { client.stop() }

        awaitCondition("fresh right frame marks delivery of the backlog") {
            client.latest(left: 3, right: 4).right.snapshot.elapsed == 8
        }
        XCTAssertNil(
            client.latest(left: 3, right: 4).left.snapshot.elapsed, "Old left frames did not become fresh on arrival"
        )
        try server.freshLeft()
        awaitCondition("fresh left frame revives timing") {
            client.latest(left: 3, right: 4).left.snapshot.elapsed == 3
        }
        server.disconnectFirst()
        awaitCondition("new connection got a different session's first frame") {
            client.latest(left: 3, right: 4).left.proofKey?.load.sessionId == otherSession
        }
        XCTAssertEqual(client.latest(left: 3, right: 4).left.snapshot.elapsed, 6)
        XCTAssertNil(client.latest(left: 3, right: 4).right.snapshot.elapsed, "No readings leak across a disconnect")
        client.stop()
        XCTAssertNil(client.latest(left: 3, right: 4).left.proofKey)
    }
}

private final class WaveformLoopback: @unchecked Sendable {
    private let queue = DispatchQueue(label: "s8-preview.waveform.loopback-test")
    private let listener: NWListener
    private var peers: [NWConnection] = []

    var port: UInt16? {
        listener.port?.rawValue
    }

    init() throws {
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
            peer.stateUpdateHandler = { [weak peer] state in
                guard case .ready = state, let peer else { return }
                do {
                    let now = LiveWaveformClock.now()
                    if index == 0 {
                        try send(source(1, at: now - 550), to: peer)
                        for sequence in 2 ... 21 {
                            try send(deck(UInt64(sequence), at: now - 500 + Double(sequence), time: 11), to: peer)
                        }
                        try send(deck(22, at: now, number: 4, time: 8), to: peer)
                    } else {
                        try send(source(1, at: now, session: otherSession), to: peer)
                        try send(deck(2, at: now, time: 6, session: otherSession), to: peer)
                    }
                } catch {
                    XCTFail("Cannot encode synthetic loopback frames: \(error)")
                }
            }
            peer.start(queue: queue)
        }
        listener.start(queue: queue)
    }

    func freshLeft() throws {
        try queue.sync {
            let peer = try XCTUnwrap(peers.first)
            try send(deck(23, at: LiveWaveformClock.now(), time: 3), to: peer)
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

private func send(_ frame: [String: Any], to peer: NWConnection) throws {
    let context = NWConnection.ContentContext(
        identifier: "deck-state/2", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)]
    )
    let encoded = try JSONSerialization.data(withJSONObject: frame)
    peer.send(content: encoded, contentContext: context, isComplete: true, completion: .contentProcessed { error in
        XCTAssertNil(error)
    })
}
