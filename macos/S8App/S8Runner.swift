import Foundation
import S8Agent

enum RunState: Equatable {
    case stopped
    case checking
    case stoppingAgent
    case starting
    case running
    case stopping
    case recovering
    case failed(String)

    var title: String {
        switch self {
        case .stopped: "Stopped"
        case .checking: "Checking"
        case .stoppingAgent: "Stopping NIHardwareAgent"
        case .starting: "Starting"
        case .running: "Running"
        case .stopping: "Stopping"
        case .recovering: "Restoring NIHardwareAgent"
        case .failed: "Stopped with a problem"
        }
    }

    var isIdle: Bool {
        switch self {
        case .stopped, .failed: true
        default: false
        }
    }

    var canStop: Bool {
        switch self {
        case .checking, .stoppingAgent, .starting, .running: true
        default: false
        }
    }
}

/// The kit launcher's sequence as a state machine: checks, mappings, NIHardwareAgent
/// stop, S8Host, and the agent's restore on every way out.
@MainActor
final class S8Runner {
    static let agentStoppedKey = "agentStoppedByApp"

    var onChange: (() -> Void)?
    private(set) var state: RunState = .stopped {
        didSet { onChange?() }
    }

    private(set) var detail = "" {
        didSet { onChange?() }
    }

    private(set) var logURL: URL?
    private(set) var mappingName: String?

    private let probe: SystemProbe
    private let agent: AgentControlling
    private let host: HostLaunching
    private let mappings: MappingInstaller
    private let defaults: UserDefaults
    private let makeLog: () -> RunLog
    private var running: HostRunning?
    private var stopWaiters: [CheckedContinuation<Void, Never>] = []

    init(
        probe: SystemProbe,
        agent: AgentControlling,
        host: HostLaunching,
        mappings: MappingInstaller,
        defaults: UserDefaults = .standard,
        makeLog: @escaping () -> RunLog = { RunLog() }
    ) {
        self.probe = probe
        self.agent = agent
        self.host = host
        self.mappings = mappings
        self.defaults = defaults
        self.makeLog = makeLog
    }

    var agentStoppedByApp: Bool {
        defaults.bool(forKey: Self.agentStoppedKey)
    }

    func start(_ preferences: S8Preferences, confirmDjayRestart: ([String]) async -> Bool) async {
        guard state.isIdle, !Task.isCancelled else { return }
        guard !agentStoppedByApp else {
            state = .failed("Restore NIHardwareAgent before starting again. Keep Controller Editor closed.")
            return
        }
        detail = ""
        state = .checking
        do {
            try checkBeforeStop(promptForAccessibility: true)
            mappingName = try mappings.mappingName(for: preferences.layout)
            let installed = try mappings.installMissing(layout: preferences.layout)
            if !installed.isEmpty, await !confirmDjayRestart(installed) {
                await finish()
                return
            }
            guard canContinueStartup else {
                await finish()
                return
            }
            try await takeOverAndLaunch(preferences)
        } catch is CancellationError {
            await finish()
        } catch {
            await finish(error.localizedDescription)
        }
    }

    private var canContinueStartup: Bool {
        state != .stopping && !Task.isCancelled
    }

    private func checkBeforeStop(promptForAccessibility: Bool) throws {
        if let issue = Preflight.firstIssue(probe, promptForAccessibility: promptForAccessibility) {
            throw issue
        }
        guard agent.isRunning() else { throw PreflightIssue.agentNotRunning }
    }

    private func takeOverAndLaunch(_ preferences: S8Preferences) async throws {
        try checkBeforeStop(promptForAccessibility: false)
        state = .stoppingAgent
        defaults.set(true, forKey: Self.agentStoppedKey)
        try await agent.stop()
        guard canContinueStartup else { throw CancellationError() }
        try launch(preferences)
    }

    private func launch(_ preferences: S8Preferences) throws {
        let log = makeLog()
        logURL = log.url
        let arguments = preferences.hostArguments(bridge: host.bridge)
        log.write("Kontrol S8 Bridge \(Self.version): S8Host \(arguments.joined(separator: " "))")
        if let issue = Preflight.firstIssue(probe, promptForAccessibility: false) {
            throw issue
        }
        guard !agent.isRunning() else { throw AgentError.stopFailed }
        state = .starting
        do {
            running = try host.launch(
                arguments: arguments,
                onLine: { [weak self] line in
                    log.write(line)
                    guard Self.isNotable(line) else { return }
                    Task { @MainActor in self?.handle(line) }
                },
                onExit: { [weak self] status in
                    log.write("S8Host exited with status \(status)")
                    Task { await self?.hostExited(status) }
                }
            )
        } catch {
            log.write("cannot start S8Host: \(error.localizedDescription)")
            throw HostLaunchError(message: "Cannot start S8Host: \(error.localizedDescription)")
        }
    }

    func stop() async {
        guard !state.isIdle else { return }
        if state.canStop {
            state = .stopping
            running?.stop()
        }
        await withCheckedContinuation { stopWaiters.append($0) }
    }

    /// Stops S8Host and makes sure the agent runs again; used on quit.
    func shutdown() async {
        await stop()
        await recoverAgent()
    }

    /// After a crash of this app the agent may still be stopped; start it again.
    func recoverAgent() async {
        guard agentStoppedByApp, state.isIdle else { return }
        await finish()
    }

    func installMappings() throws -> [String] {
        try mappings.installMissing()
    }

    func handle(_ line: String) {
        guard state == .starting || state == .running else { return }
        if line.contains("MIDI_FULL_READY"), state == .starting {
            state = .running
            if let mappingName {
                detail = "In djay, select \(mappingName) for Kontrol S8 MIDI Full."
                let rollback = mappings.destination.appendingPathComponent("Kontrol S8 Bridge Evan r4.djayMidiMapping")
                let evan = mappingName.hasPrefix(S8Layout.evan.mappingPrefix)
                if evan, FileManager.default.fileExists(atPath: rollback.path) {
                    detail += " Evan r4 stays as rollback."
                }
            }
        } else if line.contains("S8_LEDS_DISABLED") {
            detail = "Deck LEDs are off after a write error; MIDI goes on."
        } else if line.contains("S8_FEEDBACK_DISABLED") {
            detail = "djay feedback is off for this run; MIDI goes on."
        } else if let range = line.range(of: "S8Host: ") {
            detail = String(line[range.upperBound...])
        } else if line.contains(" ERROR ") {
            detail = String(line.suffix(160))
        }
    }

    private func hostExited(_ status: Int32) async {
        running = nil
        let reason = detail.isEmpty ? "" : " \(detail)"
        await finish(state == .stopping ? nil : "S8Host stopped with status \(status).\(reason)")
    }

    private func finish(_ message: String? = nil) async {
        var failure = message
        if agentStoppedByApp {
            state = .recovering
            failure = await restoreAgent(after: message)
        }
        detail = ""
        state = failure.map(RunState.failed) ?? .stopped
        let waiters = stopWaiters
        stopWaiters.removeAll()
        waiters.forEach { $0.resume() }
    }

    private func restoreAgent(after message: String?) async -> String? {
        var attemptedRestore = false
        do {
            let others = probe.otherBridgeProcesses()
            guard others.isEmpty else { throw PreflightIssue.otherBridge(others) }
            attemptedRestore = true
            try await agent.restore()
            defaults.set(false, forKey: Self.agentStoppedKey)
            return message
        } catch {
            let summary = attemptedRestore && agent.isRunning()
                ? "NIHardwareAgent is running, but recovery is still pending."
                : "Could not restore NIHardwareAgent."
            let reason = error.localizedDescription
            return [message, summary, message?.contains(reason) == true ? nil : reason,
                    "Keep Controller Editor closed and retry recovery."].compactMap { $0 }.joined(separator: " ")
        }
    }

    nonisolated static func isNotable(_ line: String) -> Bool {
        ["MIDI_FULL_READY", "S8_LEDS_DISABLED", "S8_FEEDBACK_DISABLED", "S8Host: ", " ERROR "]
            .contains { line.contains($0) }
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "dev"
        let commit = info?["S8BridgeCommit"] as? String ?? "dev"
        return "\(short) (\(commit))"
    }
}

private struct HostLaunchError: LocalizedError {
    let message: String
    var errorDescription: String? {
        message
    }
}
