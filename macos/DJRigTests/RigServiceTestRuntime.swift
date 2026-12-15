@testable import DJRig
import Foundation

@MainActor
final class ServiceRuntime: RigServiceRuntime {
    enum Call: Equatable {
        case claim
        case probe
        case launch
        case delay(UInt64)
    }

    private(set) var calls: [Call] = []
    private(set) var children: [ServiceChild] = []
    var availability: [RigServicePorts] = []
    var claimAvailable = true
    var bundleAvailable = true
    var failLaunch = false
    var startupCrashes = 0
    var refuseStop = false
    var onDeferredLaunch: (() -> Void)?
    var onLaunchCancelled: (@Sendable () -> Void)?
    var onPause: (() -> Void)?
    private var pendingLaunch: CheckedContinuation<Void, Never>?
    private var monitor: Task<Void, any Error>?

    func acquire() async throws -> (any RigServiceLease)? {
        calls.append(.claim)
        return claimAvailable ? ServiceLease() : nil
    }

    func ports() async -> RigServicePorts {
        calls.append(.probe)
        return availability.isEmpty ? .available : availability.removeFirst()
    }

    func launchBundled(holding _: any RigServiceLease) async throws -> (any RigServiceChild)? {
        calls.append(.launch)
        if failLaunch {
            throw CocoaError(.fileReadNoPermission)
        }
        guard bundleAvailable else { return nil }
        if let onDeferredLaunch, let onLaunchCancelled {
            await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    pendingLaunch = continuation
                    onDeferredLaunch()
                }
            } onCancel: {
                onLaunchCancelled()
            }
        }
        let child = ServiceChild(refusesStop: refuseStop)
        children.append(child)
        return child
    }

    func finishLaunch() {
        pendingLaunch?.resume()
        pendingLaunch = nil
    }

    func resumeMonitor() {
        monitor?.cancel()
    }

    func pause(milliseconds: UInt64) async throws {
        calls.append(.delay(milliseconds))
        if let child = children.last, child.isRunning, startupCrashes > 0 {
            startupCrashes -= 1
            child.isRunning = false
            return
        }
        // Tests advance backoffs and rechecks explicitly; cancellation still wakes the supervisor.
        let monitor = Task { try await Task.sleep(nanoseconds: 60_000_000_000) }
        self.monitor = monitor
        onPause?()
        await withTaskCancellationHandler {
            _ = await monitor.result
        } onCancel: {
            monitor.cancel()
        }
        self.monitor = nil
        try Task.checkCancellation()
    }
}

private final class ServiceLease: RigServiceLease {}

/// The test runtime and all test inspection run on the main actor.
final class ServiceChild: RigServiceChild, @unchecked Sendable {
    private(set) var stopCount = 0
    var isRunning = true
    var refusesStop: Bool
    var ownsPorts = true

    func ownsReceiverPorts() async -> Bool {
        ownsPorts
    }

    init(refusesStop: Bool) {
        self.refusesStop = refusesStop
    }

    func stop() async -> Bool {
        stopCount += 1
        if refusesStop {
            return false
        }
        isRunning = false
        return true
    }
}
