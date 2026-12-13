import Combine
import Foundation
import S8Agent
import S8Views

@MainActor
protocol RigDriving: AnyObject {
    func launch(
        layout: String,
        native: Bool,
        onLine: @escaping @MainActor (String) -> Void,
        onExit: @escaping @MainActor (Int32) -> Void
    ) throws
    func present(left: RigPageInput, right: RigPageInput)
    func stop() async
}

@MainActor
final class RigHardware: ObservableObject {
    private enum Phase {
        case idle, preparing, starting, running, stopping, recovering
    }

    @Published private var phase: Phase = .idle
    @Published private(set) var status = "Hardware off."
    @Published private(set) var failure: String?
    @Published private(set) var needsRecovery = false
    private(set) var feedbackAvailable = true
    /// Receives each `S8_CONTROL` and `S8_RIG` stdout line while the bridge runs, on the main actor.
    var onControl: ((String) -> Void)?

    var isIdle: Bool {
        phase == .idle
    }

    var isRunning: Bool {
        phase == .running
    }

    private let preflight: RigPreflight
    private let agent: AgentControlling
    private let driver: RigDriving
    private let mappings: RigMappings
    private let claim: () throws -> RigLease
    private var lease: RigLease?
    private var recoveryState: RigSavedState?
    private var runID: UUID?
    private var mappingInstruction = ""
    private var notices: [String] = []
    private var panelFailure: String?
    private var diagnostic: String?
    private var waiters: [CheckedContinuation<Void, Never>] = []

    convenience init() {
        self.init(
            probe: RigLiveProbe(), agent: NIAgent(), driver: RigDriver(),
            mappings: .bundled, claim: RigFileLease.claim
        )
    }

    init(
        probe: RigProbing,
        agent: AgentControlling,
        driver: RigDriving,
        mappings: RigMappings,
        claim: @escaping () throws -> RigLease
    ) {
        preflight = RigPreflight(probe: probe, agent: agent)
        self.agent = agent
        self.driver = driver
        self.mappings = mappings
        self.claim = claim
    }

    /// Read-only eligibility check before asking the operator to confirm takeover.
    func checkBeforeStart() throws {
        _ = try preflight.check()
    }

    /// Call only after the operator confirms that DJ Rig should take control of the S8.
    func start(layout: String, native: Bool = false) async {
        guard isIdle else { return }
        failure = nil
        feedbackAvailable = true
        phase = .preparing
        status = "Checking hardware…"
        panelFailure = nil
        diagnostic = nil
        notices.removeAll()
        do {
            guard let layout = RigLayout(rawValue: layout) else { throw RigHardwareError("Choose an S8 layout.") }
            let lease = try claim()
            self.lease = lease
            var state = try prepare(layout: layout, lease: lease)
            if agent.isRunning() {
                status = "Stopping NIHardwareAgent…"
                state.restoreAgent = true
                try lease.save(state)
                recoveryState = state
                needsRecovery = true
                try await agent.stop()
            }
            guard phase != .stopping, !Task.isCancelled else {
                await finish()
                return
            }
            _ = try preflight.check()
            guard !agent.isRunning() else { throw RigHardwareError("NIHardwareAgent is still running.") }
            try launch(layout: layout, native: native)
        } catch {
            await finish(failure: error.localizedDescription)
        }
    }

    func stop() async {
        switch phase {
        case .idle:
            return
        case .preparing:
            markStopping()
            await waitForFinish()
        case .starting, .running:
            markStopping()
            await driver.stop()
            await finish()
        case .stopping, .recovering:
            await waitForFinish()
        }
    }

    /// Used on application launch after a crash, and on quit after stop has completed.
    func recover() async {
        guard isIdle else { return }
        phase = .recovering
        do {
            let lease = try claim()
            self.lease = lease
            let state = try lease.load()
            needsRecovery = state.restoreAgent
            recoveryState = state.restoreAgent ? state : nil
            await finish()
        } catch {
            await finish(failure: error.localizedDescription)
        }
    }

    func present(left: RigPageInput, right: RigPageInput) {
        guard isRunning, panelFailure == nil else { return }
        driver.present(left: left, right: right)
    }

    private func prepare(layout: RigLayout, lease: RigLease) throws -> RigSavedState {
        var state = try lease.load()
        needsRecovery = state.restoreAgent
        guard !state.restoreAgent else {
            throw RigHardwareError("Restore NIHardwareAgent before starting hardware again.")
        }
        let djay = try preflight.check()
        let plan = try mappings.prepare(layout)
        mappingInstruction = plan.selectionInstruction
        let restartMessage = "Restart djay Pro after mapping installation. \(mappingInstruction)"
        guard !djay.contains(where: state.restartDjay.contains) else {
            throw RigHardwareError(restartMessage)
        }
        if try plan.installMissing(beforeCopying: {
            state.restartDjay = djay
            try lease.save(state)
        }) {
            throw RigHardwareError(restartMessage)
        }
        if !state.restartDjay.isEmpty {
            state.restartDjay = []
            try lease.save(state)
        }
        return state
    }

    private func launch(layout: RigLayout, native: Bool) throws {
        let id = UUID()
        runID = id
        phase = .starting
        status = "Starting the S8 bridge… \(mappingInstruction)"
        do {
            try driver.launch(
                layout: layout.rawValue,
                native: native,
                onLine: { [weak self] in self?.handleLine($0, id: id) },
                onExit: { [weak self] in self?.handleExit($0, id: id) }
            )
        } catch {
            throw RigHardwareError("Could not start the S8 bridge: \(error.localizedDescription)")
        }
    }

    private func handleLine(_ line: String, id: UUID) {
        guard runID == id, phase == .starting || isRunning else { return }
        if line.hasPrefix("S8_CONTROL ") || line.hasPrefix("S8_RIG ") {
            onControl?(line)
            return
        }
        let screenFailed = "S8_SCREEN_STATUS failed "
        if line.hasPrefix(screenFailed) {
            let reason = line.dropFirst(screenFailed.count).prefix(160)
            panelFailure = "S8 panels stopped: \(reason). Restart hardware to retry."
        } else if line.contains("MIDI_FULL_READY") {
            phase = .running
        } else if line.contains("S8_LEDS_DISABLED") {
            feedbackAvailable = false
            addNotice("Deck LEDs are off after a write error; MIDI continues.")
        } else if line.contains("S8_FEEDBACK_DISABLED") {
            feedbackAvailable = false
            addNotice("djay feedback is off for this run; MIDI continues.")
        } else if isBridgeError(line) {
            diagnostic = String(line.suffix(160))
        } else {
            return
        }
        let summary = isRunning ? "Hardware running." : "Starting the S8 bridge…"
        let details = [panelFailure, diagnostic].compactMap { $0 }
        status = ([summary, mappingInstruction] + notices + details).joined(separator: " ")
    }

    private func isBridgeError(_ line: String) -> Bool {
        line.contains(" ERROR ") || line.hasPrefix("Error:") || line.hasPrefix("error:")
    }

    private func addNotice(_ notice: String) {
        if !notices.contains(notice) {
            notices.append(notice)
        }
    }

    private func handleExit(_ code: Int32, id: UUID) {
        guard runID == id, phase == .starting || isRunning else { return }
        markStopping()
        let reason = (panelFailure ?? diagnostic).map { " \($0)" } ?? ""
        let message = "The S8 bridge exited with status \(code).\(reason) "
            + "Check the S8 connection and quit any other S8 controller app before trying again."
        Task { await finish(failure: message) }
    }

    private func markStopping() {
        phase = .stopping
        status = "Stopping hardware…"
    }

    private func waitForFinish() async {
        await withCheckedContinuation { waiters.append($0) }
    }

    private func finish(failure message: String? = nil) async {
        runID = nil
        failure = message
        status = message ?? "Hardware off."
        if let lease, let recoveryState {
            do {
                try await restoreAgent(lease: lease, state: recoveryState)
            } catch {
                let recoveryFailure = "Could not restore NIHardwareAgent: \(error.localizedDescription) "
                    + "Retry recovery or open NIHardwareAgent manually."
                let combined = message.map { "\($0) \(recoveryFailure)" } ?? recoveryFailure
                failure = combined
                status = combined
            }
        }
        recoveryState = nil
        lease = nil
        phase = .idle
        let finished = waiters
        waiters.removeAll()
        for waiter in finished {
            waiter.resume()
        }
    }

    private func restoreAgent(lease: RigLease, state: RigSavedState) async throws {
        if !agent.isRunning() {
            try preflight.requireNoCompetitor()
            try await agent.restore()
        }
        var cleared = state
        cleared.restoreAgent = false
        try lease.save(cleared)
        needsRecovery = false
    }
}
