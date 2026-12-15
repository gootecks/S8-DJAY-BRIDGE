import Combine
import Foundation

protocol RigServiceLease: AnyObject, Sendable {}

protocol RigServiceChild: AnyObject, Sendable {
    var isRunning: Bool { get }
    func ownsReceiverPorts() async -> Bool
    func stop() async -> Bool
}

enum RigServicePorts: Equatable, Sendable {
    case available
    case telemetryOccupied
    case oscOccupied
    case unverified
}

@MainActor
protocol RigServiceRuntime {
    func acquire() async throws -> (any RigServiceLease)?
    func ports() async -> RigServicePorts
    func launchBundled(holding lease: any RigServiceLease) async throws -> (any RigServiceChild)?
    func pause(milliseconds: UInt64) async throws
}

extension RigReadout {
    var isServiceConnected: Bool {
        // The feed reports "No telemetry" only after accepting a compatible source baseline.
        // A replayed baseline proves compatibility, not fresh deck or source observations.
        source != nil || health == "No telemetry"
    }

    var hasLiveDeckData: Bool {
        guard health == "Live", source?.state == .receiving else { return false }
        return deckReadings.values.contains { reading in
            guard reading.hasLoadedTrack, let age = reading.observationAgeMilliseconds else { return false }
            return age >= 0 && age < RigFeedState.maxObservationAge
        }
    }
}

/// Manages only the bundled producer. RigFeed remains the sole telemetry subscriber.
@MainActor
final class RigService: ObservableObject {
    private enum LaunchAttempt {
        case blocked, missing, started(any RigServiceChild)
    }

    private static let restartDelays: [UInt64] = [250, 500, 1000]
    private static let recheckDelay: UInt64 = 1000
    private static let maximumRecheckDelay: UInt64 = 8000
    private let runtime: any RigServiceRuntime
    private var active = false
    private var connected = false
    private var restart = 0
    private var worker: Task<Void, Never>?
    private var child: (any RigServiceChild)?
    private var reportedExit = false
    private var lossGeneration: UInt64 = 0
    private var detail = "Checking for djaykit…"
    @Published private(set) var status = "Checking for djaykit…"

    convenience init() {
        self.init(runtime: RigServiceProcess())
    }

    init(runtime: any RigServiceRuntime) {
        self.runtime = runtime
    }

    var isUsingBundled: Bool {
        active && connected && child?.isRunning == true
    }

    /// A WebSocket failure is not a child exit. Check the process before every deck sample so
    /// the client can discard its old source without waiting for the supervisor's next wake-up.
    var receiverLoss: UInt64 {
        if active, !reportedExit, child?.isRunning == false {
            reportedExit = true
            lossGeneration += 1
        }
        return lossGeneration
    }

    /// A compatible WebSocket plus a running child is not proof that the child owns either port.
    func verifiedReceiver() async -> ObjectIdentifier? {
        guard isUsingBundled, let child, await child.ownsReceiverPorts(),
              isUsingBundled, self.child === child else { return nil }
        return ObjectIdentifier(child)
    }

    func stillUsesReceiver(_ receiver: ObjectIdentifier) -> Bool {
        isUsingBundled && child.map(ObjectIdentifier.init) == receiver
    }

    func observe(_ readout: RigReadout) {
        let connected = readout.isServiceConnected
        guard connected != self.connected else { return }
        self.connected = connected
        // A compatible feed ends the current failure streak, even without fresh OSC.
        if connected {
            restart = 0
        }
        publishStatus()
    }

    func start() {
        guard !active else { return }
        active = true
        restart = 0
        schedule()
    }

    func stop() async {
        active = false
        worker?.cancel()
        await worker?.value
        guard !active else { return }
        connected = false
        report(child == nil ? "Service monitoring stopped." : "Bundled djaykit did not stop.")
    }

    private func schedule() {
        guard active, worker == nil else { return }
        worker = Task { [weak self] in
            guard let self else { return }
            await supervise()
            if Task.isCancelled, let child, await child.stop() {
                self.child = nil
            }
            worker = nil
            if Task.isCancelled {
                schedule()
            }
        }
    }

    private func supervise() async {
        do {
            // A previously owned child can still hold the lease after a shutdown timeout.
            if let child {
                report("Previous bundled djaykit is still stopping.")
                while child.isRunning {
                    try await runtime.pause(milliseconds: 500)
                }
                self.child = nil
            }
            report("Checking for djaykit…")
            try await monitor()
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            report("Could not start bundled djaykit: \(error.localizedDescription)")
        }
    }

    private func monitor() async throws {
        var recheck = Self.recheckDelay
        while true {
            try Task.checkCancellation()
            if connected {
                recheck = Self.recheckDelay
                try await runtime.pause(milliseconds: recheck)
                continue
            }
            switch try await launchIfSafe() {
            case .blocked:
                try await runtime.pause(milliseconds: recheck)
                recheck = min(recheck * 2, Self.maximumRecheckDelay)
            case .missing:
                report("Bundled djaykit is missing or not executable. Reinstall DJ Rig to restore it.")
                return // Keep observing external connections without attempting another launch.
            case let .started(child):
                recheck = Self.recheckDelay
                self.child = child
                reportedExit = false
                try Task.checkCancellation()
                try await monitorChild(child)
                guard restart < Self.restartDelays.count else {
                    report("Bundled djaykit stopped repeatedly. Relaunch DJ Rig to try again.")
                    // Stop spawning, but a later compatible external feed can rearm recovery.
                    while restart == Self.restartDelays.count {
                        try await runtime.pause(milliseconds: Self.maximumRecheckDelay)
                    }
                    continue
                }
                let delay = Self.restartDelays[restart]
                restart += 1
                report("Bundled djaykit exited; retrying…")
                try await runtime.pause(milliseconds: delay)
            }
        }
    }

    private func monitorChild(_ child: any RigServiceChild) async throws {
        report("Bundled djaykit started; waiting for a compatible feed.")
        while child.isRunning {
            try await runtime.pause(milliseconds: 500)
        }
        _ = receiverLoss
        self.child = nil
    }

    private func launchIfSafe() async throws -> LaunchAttempt {
        let lease = try await runtime.acquire()
        try Task.checkCancellation()
        guard !connected else { return .blocked }
        guard let lease else {
            report("Another DJ Rig owns the service; leaving it alone.")
            return .blocked
        }
        let ports = await runtime.ports()
        try Task.checkCancellation()
        guard !connected else { return .blocked }
        switch ports {
        case .available:
            if let child = try await runtime.launchBundled(holding: lease) {
                return .started(child)
            }
            try Task.checkCancellation()
            return .missing
        case .telemetryOccupied:
            report("Deck feed port 10002 is in use; waiting for a compatible djaykit feed.")
        case .oscOccupied:
            report("OSC port 10000 is in use; leaving the existing receiver alone.")
        case .unverified:
            report("Could not verify that the djaykit ports are free; not starting a receiver.")
        }
        return .blocked
    }

    private func report(_ detail: String) {
        self.detail = detail
        publishStatus()
    }

    private func publishStatus() {
        let message = if connected {
            isUsingBundled ? "Using bundled djaykit." : "Using an existing djaykit service."
        } else {
            detail
        }
        if status != message {
            status = message
        }
    }
}
