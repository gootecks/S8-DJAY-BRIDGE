import Foundation
import S8Views

/// The loopback subscription also carries manually requested mix tags. Its serial queue owns all mutations.
final class RigFeed: @unchecked Sendable {
    private static let initialRetryDelay = 0.25

    private let endpoint: URL
    private let queue = DispatchQueue(label: "dj-rig.deck-state.socket")
    private let decoder = HubFrame.makeDecoder()
    private var session: URLSession?
    private var socket: URLSessionWebSocketTask?
    private var socketRequestedAt = 0.0
    private var rejectedRedirect = false
    private var state = RigFeedState()
    private var mixTags = RigMixTags()
    private var retryDelay = RigFeed.initialRetryDelay
    private var diagnostics: RigFeedDiagnostics?

    init(port: UInt16 = 10002, runLog: RigRunLog? = nil) {
        guard let endpoint = URL(string: "ws://127.0.0.1:\(port)/v2") else {
            preconditionFailure("Invalid loopback rig feed WebSocket URL")
        }
        self.endpoint = endpoint
        diagnostics = runLog.map { log in RigFeedDiagnostics { log.record(.deckFeed($0)) } }
    }

    deinit {
        session?.invalidateAndCancel()
    }

    func start() {
        queue.sync {
            guard session == nil else { return }
            let configuration = URLSessionConfiguration.ephemeral
            configuration.connectionProxyDictionary = [
                "HTTPEnable": false, "HTTPSEnable": false, "SOCKSEnable": false,
                "ProxyAutoConfigEnable": false, "ProxyAutoDiscoveryEnable": false
            ]
            configuration.timeoutIntervalForRequest = 5
            let session = URLSession(
                configuration: configuration,
                delegate: RigSocketDelegate(self),
                delegateQueue: nil
            )
            self.session = session
            retryDelay = Self.initialRetryDelay
            state = RigFeedState(phase: .connecting)
            connect(session)
        }
    }

    func stop() {
        queue.sync {
            guard let stoppedSession = session else { return }
            session = nil
            diagnostics?.connection(.stopped)
            clearConnection(phase: .offline)
            stoppedSession.invalidateAndCancel()
        }
    }

    func snapshot() -> RigReadout {
        queue.sync {
            let now = RigMonotonicClock.now()
            let readout = state.snapshot(at: now)
            diagnostics?.sample(readout, at: now)
            return readout
        }
    }

    func requestMixTag(didStore: @escaping @Sendable (UInt64) -> Void = RigMixTags.logConfirmation) {
        queue.async { [weak self] in
            guard let self, let socket, let sessionID = state.tagSessionID else { return }
            let request = mixTags.request(sessionID: sessionID, at: RigMonotonicClock.now(), didStore: didStore)
            socket.send(.string(request.message)) { [weak self] error in
                guard error != nil, let self else { return }
                queue.async { [weak self] in self?.mixTags.discard(request.id) }
            }
        }
    }

    private func connect(_ session: URLSession) {
        var request = URLRequest(url: endpoint)
        request.setValue("1", forHTTPHeaderField: "X-DJ-Rig-Coach")
        let socket = session.webSocketTask(with: request)
        socket.maximumMessageSize = 16 * 1024
        self.socket = socket
        socketRequestedAt = RigMonotonicClock.now()
        rejectedRedirect = false
        socket.resume()
    }

    fileprivate func didOpen(_ socket: URLSessionWebSocketTask) {
        queue.async { [weak self] in
            guard let self, self.socket === socket else { return }
            state = RigFeedState(phase: .open, requestedAt: socketRequestedAt, openedAt: RigMonotonicClock.now())
            diagnostics?.connection(.upgraded)
            receive(on: socket)
        }
    }

    private func receive(on socket: URLSessionWebSocketTask) {
        socket.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case let .success(message):
                queue.async { [weak self] in
                    guard let self, self.socket === socket else { return }
                    if case let .string(text) = message {
                        let data = Data(text.utf8)
                        if let frame = try? decoder.decode(HubFrame.self, from: data) {
                            let now = RigMonotonicClock.now()
                            if state.receive(frame, at: now) {
                                diagnostics?.accepted(frame, at: now)
                            } else if case .incompatible = frame.payload, state.didUpgrade {
                                diagnostics?.connection(.incompatible)
                            }
                            mixTags.confirm(frame, sessionID: state.tagSessionID, at: now)
                            // A successful upgrade can still be an incompatible or silent service.
                            if retryDelay > Self.initialRetryDelay, state.hasBaseline {
                                retryDelay = Self.initialRetryDelay
                            }
                        }
                    }
                    receive(on: socket)
                }
            case let .failure(error):
                didClose(socket, error: error)
            }
        }
    }

    fileprivate func didRejectRedirect(_ task: URLSessionTask) {
        queue.async { [weak self] in
            guard let self, socket === task else { return }
            rejectedRedirect = true
        }
    }

    fileprivate func didClose(_ socket: URLSessionWebSocketTask, error: Error? = nil) {
        queue.async { [weak self] in
            guard let self, self.socket === socket, let session else { return }
            let failedUpgrade = !state.didUpgrade && (rejectedRedirect || Self.failedUpgrade(socket.response, error))
            let outcome: RigFeedDiagnostics.Connection = if state.didUpgrade {
                .disconnected
            } else {
                failedUpgrade ? .upgradeFailed : .unavailable
            }
            diagnostics?.connection(outcome)
            clearConnection(phase: failedUpgrade ? .upgradeFailed : .offline)
            queue.asyncAfter(deadline: .now() + retryDelay) { [weak self, weak session] in
                guard let self, let session, self.session === session else { return }
                connect(session)
            }
            retryDelay = min(retryDelay * 2, 4)
        }
    }

    private static func failedUpgrade(_ response: URLResponse?, _ error: Error?) -> Bool {
        if let response = response as? HTTPURLResponse, response.statusCode != 101 {
            return true
        }
        let code = (error as? URLError)?.code
        return code == .badServerResponse || code == .cannotParseResponse
    }

    private func clearConnection(phase: RigFeedState.Phase) {
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        mixTags = RigMixTags()
        state = RigFeedState(phase: phase)
    }
}

struct RigFeedState {
    enum Phase { case offline, connecting, open, upgradeFailed, incompatible }

    static let maxObservationAge = 1000.0
    private static let baselineWait = 1000.0
    private static let maxTransportLag = 250.0
    private static let futureTolerance = 1.0

    struct Slot {
        let timing: HubFrame.Timing
        let generation: UInt64
        let ejected: Bool
        var reading: HubFrame.Deck?
        var observation: Double?
        var resolvedTrackID: String?
        var conflictingTrack = false
        var phraseBarrier: UInt64?

        mutating func recordIdentity(_ trackID: String?) {
            guard let trackID else { return }
            conflictingTrack = conflictingTrack || resolvedTrackID.map { $0 != trackID } == true
            resolvedTrackID = trackID
        }
    }

    private let phase: Phase
    private let requestedAt: Double
    private let openedAt: Double?
    private var establishedSession = false
    private var source: HubFrame.SourceState?
    private var sourceTiming: HubFrame.Timing?
    private var sourceObservation: Double?
    private var slots: [Int: Slot] = [:]

    init(phase: Phase = .offline, requestedAt: Double = 0, openedAt: Double? = nil) {
        self.phase = phase
        self.requestedAt = requestedAt
        self.openedAt = openedAt
    }

    var tagSessionID: String? {
        phase == .open && establishedSession ? sourceTiming?.sessionId : nil
    }

    var didUpgrade: Bool {
        phase == .open || phase == .incompatible
    }

    var hasBaseline: Bool {
        source != nil
    }

    /// Returns true only for a source or deck frame that passed the subscription's acceptance fences.
    @discardableResult
    mutating func receive(_ frame: HubFrame, at now: Double) -> Bool {
        guard phase == .open else { return false }
        switch frame.payload {
        case .tagAck, .ignored: return false
        case .incompatible:
            self = Self(phase: .incompatible)
            return false
        case let .source(state, timing): return receiveSource(state, timing: timing, at: now)
        case let .deck(deck, timing): return receiveDeck(deck, timing: timing, at: now)
        }
    }

    private mutating func receiveSource(
        _ state: HubFrame.SourceState, timing: HubFrame.Timing, at now: Double
    ) -> Bool {
        guard now - timing.published >= -Self.futureTolerance else { return false }
        if let sourceTiming {
            if sourceTiming.sessionId == timing.sessionId {
                guard precedes(sourceTiming, timing) else { return false }
            } else {
                // A replayed baseline can identify the protocol, but cannot lock out the actual new session.
                guard !establishedSession, timing.published >= requestedAt else { return false }
                slots.removeAll()
            }
        }
        establishedSession = establishedSession || timing.published >= requestedAt
        source = state
        sourceTiming = timing
        sourceObservation = observation(timing, at: now)
        // A new source baseline supersedes all earlier deck values, but not generation/eject fences.
        for number in 1 ... 4 {
            guard let slot = slots[number], state != .receiving || precedes(slot.timing, timing) else { continue }
            // Keep producer-supplied display history across source transitions, never its observation.
            if slot.reading?.state != .stale {
                slots[number]?.reading = nil
            }
            slots[number]?.observation = nil
        }
        return true
    }

    private mutating func receiveDeck(_ deck: HubFrame.Deck, timing: HubFrame.Timing, at now: Double) -> Bool {
        // Ordering is per deck plus the source barrier: the producer may coalesce motion per deck.
        // The producer can announce source expiry before publishing stale deck frames.
        guard source == .receiving || (source == .stale && deck.state == .stale),
              let sourceTiming, sourceTiming.sessionId == timing.sessionId,
              precedes(sourceTiming, timing), timing.published >= requestedAt,
              now - timing.published >= -Self.futureTolerance
        else { return false }
        let previous = slots[deck.deck]
        guard previous.map({ precedes($0.timing, timing) && deck.loadGeneration >= $0.generation }) != false else {
            return false
        }
        let alreadyEjected = previous.map { $0.generation == deck.loadGeneration && $0.ejected } == true
        guard !alreadyEjected || deck.loaded != true else { return false }
        let timely = now - timing.published < Self.maxTransportLag
        establishedSession = establishedSession || timely
        // Delayed frames can revoke evidence (especially an eject/new load), but never establish it.
        var next = Slot(
            timing: timing, generation: deck.loadGeneration, ejected: alreadyEjected || deck.state == .unloaded,
            reading: timely ? deck : nil,
            observation: timely && source == .receiving ? timing.observation(at: now) : nil
        )
        if let previous, previous.generation == next.generation {
            next.resolvedTrackID = previous.resolvedTrackID
            next.conflictingTrack = previous.conflictingTrack
        }
        next.recordIdentity(deck.resolvedTrackID)
        next.phraseBarrier = next.phraseBreak(after: previous) ? timing.sequence : previous?.phraseBarrier
        slots[deck.deck] = next
        return true
    }

    private func observation(_ timing: HubFrame.Timing, at now: Double) -> Double? {
        guard timing.published >= requestedAt, now - timing.published < Self.maxTransportLag else { return nil }
        return timing.observation(at: now)
    }

    private func precedes(_ older: HubFrame.Timing, _ newer: HubFrame.Timing) -> Bool {
        older.sequence < newer.sequence && older.published <= newer.published
    }

    func snapshot(at now: Double) -> RigReadout {
        // A source message is only a transition/baseline; fresh deck observations also prove activity.
        let active = source == .receiving && (isFresh(sourceObservation, at: now)
            || slots.values.contains { isFresh($0.observation, at: now) })
        let health: String = switch phase {
        case .offline: "Offline"
        case .connecting: "Connecting"
        case .upgradeFailed: "WebSocket upgrade failed"
        case .incompatible: "Incompatible deck-state feed"
        case .open where source == nil:
            openedAt.map { now - $0 >= Self.baselineWait } == true
                ? "No deck-state/2 baseline" : "Awaiting deck-state/2 baseline"
        case .open: active ? "Live" : "No telemetry"
        }
        let sourceReading: RigSourceReading? = if establishedSession, let source, let sourceTiming {
            RigSourceReading(
                sessionId: sourceTiming.sessionId, state: source,
                observationAgeMilliseconds: age(sourceObservation, at: now)
            )
        } else {
            nil
        }
        var decks: [Int: DeckSnapshot] = [:]
        var readings: [Int: RigDeckReading] = [:]
        var lastKnownTitles: [Int: String] = [:]
        for number in 1 ... 4 {
            let slot = slots[number]
            decks[number] = deckSnapshot(number, slot: slot, active: active, health: health, at: now)
            if let slot {
                let slotAge = age(slot.observation, at: now)
                let freshDeck = active && slotAge.map { $0 < Self.maxObservationAge } == true ? slot.reading : nil
                if !slot.ejected, let title = slot.reading?.lastKnownTitle {
                    lastKnownTitles[number] = title
                }
                readings[number] = RigDeckReading(
                    loadGeneration: slot.generation, observationAgeMilliseconds: slotAge,
                    hasLoadedTrack: freshDeck?.hasLoadedTrack == true, observedPlaying: freshDeck?.observedPlaying,
                    loadUnknown: freshDeck == nil || freshDeck?.state == .unknown || freshDeck?.state == .stale,
                    trackID: slot.conflictingTrack ? nil : freshDeck?.resolvedTrackID,
                    startupTransport: freshDeck?.startupTransport,
                    transportPlaying: freshDeck?.transportPlaying
                )
            }
        }
        return RigReadout(
            health: health, decks: decks, source: sourceReading, deckReadings: readings,
            lastKnownTitles: lastKnownTitles, phraseLocks: active ? Self.phraseLocks(slots, at: now) : []
        )
    }

    private func deckSnapshot(_ deck: Int, slot: Slot?, active: Bool, health: String, at now: Double) -> DeckSnapshot {
        let notice: String
        switch (phase, source, slot?.reading?.state) {
        case (.offline, _, _), (.connecting, _, _), (.upgradeFailed, _, _), (.incompatible, _, _): notice = health
        case (.open, nil, _): notice = health
        case (_, .stale, _), (_, _, .stale): notice = "Deck telemetry stale"
        case (_, _, .unknown) where slot?.observation == nil: notice = "Deck state unknown"
        case _ where slot != nil && !isFresh(slot?.observation, at: now): notice = "Deck telemetry stale"
        case _ where active:
            if let reading = slot?.reading {
                return reading.snapshot()
            }
            notice = "Deck state unknown"
        default: notice = "No telemetry"
        }
        return DeckSnapshot(deck: deck, notice: notice)
    }

    private func isFresh(_ observation: Double?, at now: Double) -> Bool {
        age(observation, at: now).map { $0 < Self.maxObservationAge } == true
    }

    private func age(_ observation: Double?, at now: Double) -> Double? {
        observation.map { max(0, now - $0) }
    }
}

private final class RigSocketDelegate: NSObject, URLSessionWebSocketDelegate, @unchecked Sendable {
    private weak var feed: RigFeed?

    init(_ feed: RigFeed) {
        self.feed = feed
    }

    func urlSession(_: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol _: String?) {
        feed?.didOpen(webSocketTask)
    }

    func urlSession(
        _: URLSession, webSocketTask: URLSessionWebSocketTask,
        didCloseWith _: URLSessionWebSocketTask.CloseCode, reason _: Data?
    ) {
        feed?.didClose(webSocketTask)
    }

    func urlSession(_: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let socket = task as? URLSessionWebSocketTask {
            feed?.didClose(socket, error: error)
        }
    }

    func urlSession(
        _: URLSession, task: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse,
        newRequest _: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        feed?.didRejectRedirect(task)
        completionHandler(nil)
    }
}
