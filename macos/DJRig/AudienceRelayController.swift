import Foundation

struct AudienceRelayRequest: Equatable, Sendable {
    let displayID: UInt32
    let receiver: String
    let sourceUID: String
    let macOutput: AudienceAudioDevice

    static func receiverName(_ displayName: String) -> String? {
        let suffix = " (AirPlay)"
        guard displayName.hasSuffix(suffix) else { return nil }
        let receiver = displayName.dropLast(suffix.count).trimmingCharacters(in: .whitespacesAndNewlines)
        return receiver.isEmpty || receiver.utf8.contains(0) ? nil : receiver
    }
}

struct AudienceRelayHealth: Equatable, Sendable {
    let underruns: UInt64
    let overruns: UInt64
    let latencyMS: Double
}

enum AudienceRelaySample: Sendable {
    case health(AudienceRelayHealth)
    case fault(String)
}

@MainActor
final class AudienceRelayController: ObservableObject {
    enum State: Equatable {
        case off
        case starting
        case running(AudienceRelayHealth)
        case stopping
        case fault(String)
    }

    @Published private(set) var state = State.off
    @Published private(set) var request: AudienceRelayRequest?
    private let backend: AudienceRelayBackend
    private let interval: UInt64?
    private var task: Task<Void, Never>?
    private var gate: AudienceRelayGate?
    private nonisolated static let queue = DispatchQueue(label: "DJRig.AudienceMasterRelay", qos: .userInitiated)

    init(backend: AudienceRelayBackend = .live(), interval: UInt64? = 250_000_000) {
        self.backend = backend
        self.interval = interval
    }

    deinit {
        gate?.cancel()
        task?.cancel()
        if gate != nil {
            Self.queue.async(execute: backend.stop)
        }
    }

    var busy: Bool {
        request != nil || state == .stopping
    }

    /// A confirmation is useful only for the exact display, S8 UID, and Mac output it described.
    func start(
        confirmed: AudienceRelayRequest,
        current: @escaping @MainActor () -> AudienceRelayRequest?
    ) {
        guard !busy else { return }
        guard confirmed == current() else {
            state = .fault("The display or audio route changed. Check both routes and confirm again.")
            return
        }
        request = confirmed
        state = .starting
        let gate = AudienceRelayGate()
        self.gate = gate
        let backend = backend
        task = Task { [weak self, interval] in
            let error = await Self.run {
                guard gate.valid else { return nil as String? }
                if let error = backend.audit(confirmed, true) {
                    return error
                }
                return gate.valid ? backend.start(confirmed) : nil
            }
            guard gate.valid else { return }
            if let error {
                self?.stop(fault: error)
                return
            }
            // Never poll a late start after the confirmed configuration has been revoked.
            guard let interval else { return }
            while !Task.isCancelled {
                await self?.sample(current: current)
                do { try await Task.sleep(nanoseconds: interval) } catch { return }
            }
        }
    }

    func sample(current: @MainActor () -> AudienceRelayRequest?) async {
        guard let request, let gate else { return }
        guard current() == request else {
            stop(fault: "The AirPlay display or audio route changed. Recheck both routes and confirm again.")
            return
        }
        let backend = backend
        let result = await Self.run {
            guard gate.valid else { return nil as AudienceRelaySample? }
            if let error = backend.audit(request, false) {
                return .fault(error)
            }
            return gate.valid ? backend.poll() : nil
        }
        guard gate.valid, let result else { return }
        switch result {
        case let .fault(error): stop(fault: error)
        case let .health(health):
            if health.latencyMS.isFinite, health.latencyMS >= 0 {
                let next = State.running(health)
                if next != state {
                    state = next
                }
            }
        }
    }

    func stop(fault: String? = nil) {
        guard let gate else { return }
        gate.cancel()
        self.gate = nil
        request = nil
        task?.cancel()
        state = .stopping
        let stop = backend.stop
        Self.queue.async { [weak self] in
            stop()
            Task { @MainActor in self?.state = fault.map(State.fault) ?? .off }
        }
    }

    private nonisolated static func run<T: Sendable>(_ operation: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: operation()) }
        }
    }
}

/// Cancellation remains observable on the native queue even while the main actor is busy.
private final class AudienceRelayGate: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var valid: Bool {
        lock.withLock { !cancelled }
    }

    func cancel() {
        lock.withLock { cancelled = true }
    }
}
