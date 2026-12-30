import Foundation

/// Read-only native WebSocket. Rendering, PNG writes, and proof files never run on its queue.
package final class LiveWaveformClient: @unchecked Sendable {
    private let endpoint: URL
    private let queue = DispatchQueue(label: "s8-preview.waveform.socket")
    private let decoder = waveformDecoder()
    private var session: URLSession?
    private var socket: URLSessionWebSocketTask?
    private var state = LiveWaveformState()
    private var retry = 0.25

    package init(port: UInt16) {
        guard let endpoint = URL(string: "ws://127.0.0.1:\(port)/v2") else {
            preconditionFailure("Invalid loopback waveform WebSocket URL")
        }
        self.endpoint = endpoint
    }

    deinit {
        session?.invalidateAndCancel()
    }

    package func start() {
        queue.sync {
            guard session == nil else { return }
            let configuration = URLSessionConfiguration.ephemeral
            configuration.connectionProxyDictionary = [:]
            configuration.timeoutIntervalForRequest = 5
            let session = URLSession(configuration: configuration, delegate: SocketDelegate(self), delegateQueue: nil)
            self.session = session
            retry = 0.25
            connect(session)
        }
    }

    package func stop() {
        queue.sync {
            let stoppedSession = session
            session = nil
            clearConnection()
            stoppedSession?.invalidateAndCancel()
        }
    }

    package func latest(left: Int, right: Int) -> (left: LiveWaveformReading, right: LiveWaveformReading) {
        queue.sync {
            let now = LiveWaveformClock.now()
            return (state.latest(deck: left, now: now), state.latest(deck: right, now: now))
        }
    }

    private func connect(_ session: URLSession) {
        let socket = session.webSocketTask(with: endpoint)
        socket.maximumMessageSize = 16 * 1024
        self.socket = socket
        socket.resume()
    }

    fileprivate func didOpen(_ socket: URLSessionWebSocketTask) {
        queue.async { [weak self] in
            guard let self, self.socket === socket else { return }
            retry = 0.25
            receive(on: socket)
        }
    }

    private func receive(on socket: URLSessionWebSocketTask) {
        socket.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case let .success(message):
                queue.async {
                    guard self.socket === socket else { return }
                    let data: Data? = switch message {
                    case let .string(text): Data(text.utf8)
                    case .data: nil
                    @unknown default: nil
                    }
                    if let data, let frame = try? self.decoder.decode(LiveWaveformFrame.self, from: data) {
                        self.state.receive(frame, now: LiveWaveformClock.now())
                    }
                    self.receive(on: socket)
                }
            case .failure:
                didClose(socket)
            }
        }
    }

    fileprivate func didClose(_ socket: URLSessionWebSocketTask) {
        queue.async { [weak self] in
            guard let self, self.socket === socket, let session else { return }
            clearConnection()
            queue.asyncAfter(deadline: .now() + retry) { [weak self, weak session] in
                guard let self, let session, self.session === session else { return }
                connect(session)
            }
            retry = min(retry * 2, 4)
        }
    }

    private func clearConnection() {
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        state.disconnect()
    }
}

private final class SocketDelegate: NSObject, URLSessionWebSocketDelegate, @unchecked Sendable {
    private weak var client: LiveWaveformClient?

    init(_ client: LiveWaveformClient) {
        self.client = client
    }

    func urlSession(_: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol _: String?) {
        client?.didOpen(webSocketTask)
    }

    func urlSession(
        _: URLSession, webSocketTask: URLSessionWebSocketTask,
        didCloseWith _: URLSessionWebSocketTask.CloseCode, reason _: Data?
    ) {
        client?.didClose(webSocketTask)
    }

    func urlSession(_: URLSession, task: URLSessionTask, didCompleteWithError _: Error?) {
        if let socket = task as? URLSessionWebSocketTask {
            client?.didClose(socket)
        }
    }

    func urlSession(
        _: URLSession, task _: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse,
        newRequest _: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
