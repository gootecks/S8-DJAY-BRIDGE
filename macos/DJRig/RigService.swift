import Combine
import Foundation

protocol RigServiceLease: AnyObject, Sendable {}

protocol RigServiceChild: AnyObject, Sendable {
    var isRunning: Bool { get }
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
    func launch(_ executable: URL, holding lease: any RigServiceLease) async throws -> any RigServiceChild
    func pause(milliseconds: UInt64) async throws
}

/// Optional producer ownership only. RigFeed remains the sole telemetry subscriber.
@MainActor
final class RigService: ObservableObject {
    static let preferenceKey = "DJRig.companionExecutablePath"
    private static let restartDelays: [UInt64] = [250, 500, 1000]
    private let defaults: UserDefaults
    private let runtime: any RigServiceRuntime
    private var executable: URL?
    private var active = false
    private var worker: Task<Void, Never>?
    private var child: (any RigServiceChild)?
    @Published private(set) var status = "Companion service not configured."

    var configured: Bool {
        executable != nil
    }

    convenience init(defaults: UserDefaults) {
        self.init(defaults: defaults, runtime: RigServiceProcess())
    }

    init(defaults: UserDefaults, runtime: any RigServiceRuntime) {
        self.defaults = defaults
        self.runtime = runtime
        if let path = defaults.string(forKey: Self.preferenceKey), path.hasPrefix("/") {
            executable = URL(fileURLWithPath: path, isDirectory: false)
            setIdleStatus()
        }
    }

    func configure(_ url: URL?) {
        let selection: URL?
        if let url {
            guard url.isFileURL, url.host == nil || url.host == "" || url.host == "localhost",
                  url.path.hasPrefix("/"), url.baseURL == nil
            else {
                status = "Choose a local executable using an absolute path."
                return
            }
            selection = URL(fileURLWithPath: url.path, isDirectory: false)
        } else {
            selection = nil
        }
        if let selection {
            defaults.set(selection.path, forKey: Self.preferenceKey)
        } else {
            defaults.removeObject(forKey: Self.preferenceKey)
        }
        if executable != selection {
            executable = selection
            worker?.cancel()
        }
        schedule()
    }

    func start() {
        guard !active else { return }
        active = true
        schedule()
    }

    func stop() async {
        active = false
        worker?.cancel()
        await worker?.value
        if !active {
            setIdleStatus()
        }
    }

    private func schedule() {
        guard worker == nil else { return }
        guard active, let executable else {
            setIdleStatus()
            return
        }
        worker = Task { [weak self] in
            guard let self else { return }
            await supervise(executable)
            if Task.isCancelled, let child, await child.stop() {
                self.child = nil
            }
            worker = nil
            if Task.isCancelled {
                schedule()
            }
        }
    }

    private func supervise(_ executable: URL) async {
        do {
            // If a previously owned process ignored shutdown, never launch over it.
            if let child {
                if child.isRunning {
                    status = "Previous companion service is still stopping."
                }
                while child.isRunning {
                    try await runtime.pause(milliseconds: 500)
                }
                self.child = nil
            }
            try Task.checkCancellation()
            status = "Checking companion service ports…"
            let lease = try await runtime.acquire()
            try Task.checkCancellation()
            guard let lease else {
                status = "Another DJ Rig manages the companion service."
                return
            }
            try await supervise(executable, lease: lease)
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            status = "Could not start companion service: \(error.localizedDescription)"
        }
    }

    private func supervise(_ executable: URL, lease: any RigServiceLease) async throws {
        for attempt in 0 ... Self.restartDelays.count {
            try Task.checkCancellation()
            let ports = await runtime.ports()
            try Task.checkCancellation()
            guard ports == .available else {
                setPortStatus(ports)
                return
            }
            let launched = try await runtime.launch(executable, holding: lease)
            child = launched
            try Task.checkCancellation()
            status = "Companion service started."
            while launched.isRunning {
                try await runtime.pause(milliseconds: 500)
            }
            child = nil
            guard attempt < Self.restartDelays.count else {
                status = "Companion service stopped repeatedly; choose it again to retry."
                return
            }
            status = "Companion service exited; retrying…"
            try await runtime.pause(milliseconds: Self.restartDelays[attempt])
        }
    }

    private func setPortStatus(_ ports: RigServicePorts) {
        switch ports {
        case .available: break
        case .telemetryOccupied: status = "Telemetry port is already in use; leaving it alone."
        case .oscOccupied: status = "OSC port is already in use; leaving it alone."
        case .unverified: status = "Could not verify companion service ports are free."
        }
    }

    private func setIdleStatus() {
        if child?.isRunning == true {
            status = "Companion service did not stop. No replacement will be started while it is running."
        } else {
            child = nil
            status = configured ? "Companion service configured." : "Companion service not configured."
        }
    }
}
