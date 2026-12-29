import Combine
import Foundation
import S8Agent
import S8Views

@MainActor
protocol RigDriving: AnyObject {
    func launch(
        layout: String,
        browseRoute: RigBrowseRoute,
        onLine: @escaping @MainActor (String) -> Void,
        onExit: @escaping @MainActor (Int32) -> Void
    ) throws
    func present(left: RigPageInput, right: RigPageInput)
    func sendLoad(_ deck: Int) -> Bool
    func stop() async
}

@MainActor
final class RigHardware: ObservableObject {
    enum Phase {
        case idle, preparing, starting, waitingForInput, running, readFailed, stopping, recovering
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var status = "Hardware off."
    @Published private(set) var failure: String?
    @Published private(set) var needsRecovery = false
    private(set) var feedbackAvailable = true
    /// Receives each `S8_CONTROL` and `S8_RIG` stdout line while the bridge runs, on the main actor.
    var onControl: ((String) -> Void)?
    /// Called when the current bridge stops accepting input, before a new run can start.
    var onControlEnd: (() -> Void)?

    var isIdle: Bool {
        phase == .idle
    }

    /// Warnings on the current bridge run. Restoration is expected while DJ Rig owns the hardware.
    var runWarnings: [String] {
        switch phase {
        case .starting, .waitingForInput, .running, .readFailed:
            [readFailure, panelFailure].compactMap { $0 } + notices
        default:
            []
        }
    }

    var isRunning: Bool {
        phase == .running
    }

    /// The bridge's screen worker starts before the MIDI endpoint, so pages can be sent
    /// as soon as the endpoint is up, before the first HID input arrives.
    var panelsReady: Bool {
        phase == .waitingForInput || phase == .running
    }

    private let preflight: RigPreflight
    private let agent: AgentControlling
    private let driver: RigDriving
    private let mappings: RigMappings
    private let claim: () throws -> RigLease
    private var lease: RigLease?
    private var recoveryState: RigSavedState?
    private var runID: UUID?
    private var loadRoute = RigBrowseRoute.none
    private var mappingInstruction = ""
    private var notices: [String] = []
    private var panelFailure: String?
    private var diagnostic: String?
    private var readFailure: String?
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
        try preflight.requireAgentRunning()
    }

    /// Call only after the operator confirms that DJ Rig should take control of the S8.
    func start(layout: String, browseRoute: RigBrowseRoute = .none, allowMappingChanges: Bool = true) async {
        guard isIdle, !Task.isCancelled else { return }
        failure = nil
        feedbackAvailable = true
        phase = .preparing
        status = "Checking hardware…"
        panelFailure = nil
        diagnostic = nil
        readFailure = nil
        notices.removeAll()
        do {
            guard let layout = RigLayout(rawValue: layout) else { throw RigHardwareError("Choose an S8 layout.") }
            let lease = try claim()
            self.lease = lease
            let state = try prepare(layout: layout, lease: lease, allowMappingChanges: allowMappingChanges)
            if !Task.isCancelled {
                try await stopAgent(lease: lease, state: state)
            }
            guard phase != .stopping, !Task.isCancelled else {
                await finish()
                return
            }
            _ = try preflight.check()
            guard !agent.isRunning() else { throw RigHardwareError("NIHardwareAgent is still running.") }
            try launch(layout: layout, browseRoute: browseRoute)
        } catch is CancellationError {
            await finish()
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
        case .starting, .waitingForInput, .running, .readFailed:
            markStopping()
            await driver.stop()
            await finish(failure: readFailure)
        case .stopping, .recovering:
            await waitForFinish()
        }
    }

    /// Used on application launch after a crash, and on quit after stop has completed.
    func recover(allowRestore: Bool = true) async {
        guard isIdle else { return }
        phase = .recovering
        do {
            let lease = try claim()
            self.lease = lease
            let state = try lease.load()
            needsRecovery = state.restoreAgent
            if state.restoreAgent, !allowRestore {
                await finish(failure: "Unlock performance to retry NIHardwareAgent recovery.")
                return
            }
            recoveryState = state.restoreAgent ? state : nil
            await finish()
        } catch {
            await finish(failure: error.localizedDescription)
        }
    }

    func sendLoad(_ deck: Int) -> Bool {
        isRunning && panelFailure == nil && loadRoute.owns(deck == 1 || deck == 3 ? .left : .right)
            && driver.sendLoad(deck)
    }

    func present(left: RigPageInput, right: RigPageInput) {
        guard panelsReady, panelFailure == nil else { return }
        driver.present(left: left, right: right)
    }

    private func prepare(layout: RigLayout, lease: RigLease, allowMappingChanges: Bool) throws -> RigSavedState {
        var state = try lease.load()
        needsRecovery = state.restoreAgent
        guard !state.restoreAgent else {
            throw RigHardwareError("Restore NIHardwareAgent before starting hardware again.")
        }
        let djay = try preflight.check()
        try preflight.requireAgentRunning()
        let plan = try mappings.prepare(layout)
        mappingInstruction = plan.selectionInstruction
        let restartMessage = "Restart djay Pro after mapping installation. \(mappingInstruction)"
        guard !djay.contains(where: state.restartDjay.contains) else {
            if !allowMappingChanges {
                throw RigHardwareError("Unlock performance before restarting djay Pro for the mapping change.")
            }
            throw RigHardwareError(restartMessage)
        }
        if !allowMappingChanges {
            try plan.requireInstalledSelection()
            return state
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

    private func stopAgent(lease: RigLease, state: RigSavedState) async throws {
        // Recheck after mapping preparation, before recording a recovery obligation.
        try checkBeforeStart()
        status = "Stopping NIHardwareAgent…"
        var pending = state
        pending.restoreAgent = true
        try lease.save(pending)
        recoveryState = pending
        needsRecovery = true
        try await agent.stop()
    }
}

private extension RigMappingPlan {
    func requireInstalledSelection() throws {
        let mapping = destination.appendingPathComponent(selected.lastPathComponent)
        guard let data = try? ShowArchive.read(mapping, limit: 8 * 1024 * 1024, label: "The installed mapping"),
              let document = try? S8MappingDocument(data: data),
              document.inputs.contains(where: { $0.action != nil })
        else {
            throw RigHardwareError("Unlock performance to install or repair \(selected.lastPathComponent).")
        }
    }
}

// MARK: - Bridge process callbacks

extension RigHardware {
    private func launch(layout: RigLayout, browseRoute: RigBrowseRoute) throws {
        let id = UUID()
        runID = id
        loadRoute = layout == .standard ? browseRoute : .none
        phase = .starting
        status = "Starting the S8 bridge… \(mappingInstruction)"
        do {
            try driver.launch(
                layout: layout.rawValue,
                browseRoute: browseRoute,
                onLine: { [weak self] in self?.handleLine($0, id: id) },
                onExit: { [weak self] in self?.handleExit($0, id: id) }
            )
        } catch {
            throw RigHardwareError("Could not start the S8 bridge: \(error.localizedDescription)")
        }
    }

    private func handleLine(_ line: String, id: UUID) {
        guard runID == id, phase == .starting || phase == .waitingForInput || isRunning else { return }
        if line.hasPrefix("S8_CONTROL ") || line.hasPrefix("S8_RIG ") {
            onControl?(line)
            return
        }
        let screenFailed = "S8_SCREEN_STATUS failed "
        let readFailed = "S8_BRIDGE_STATUS read_failed "
        if line.hasPrefix(readFailed) {
            phase = .readFailed
            readFailure = "S8 HID read failed: \(line.dropFirst(readFailed.count))"
        } else if line == "S8_BRIDGE_STATUS endpoint", phase == .starting {
            phase = .waitingForInput
        } else if line == "S8_BRIDGE_STATUS input", phase == .waitingForInput {
            phase = .running
        } else if line.hasPrefix(screenFailed) {
            let reason = line.dropFirst(screenFailed.count).prefix(160)
            panelFailure = "S8 panels stopped: \(reason). Restart hardware to retry."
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
        let details = [panelFailure, diagnostic].compactMap { $0 }
        status = ([bridgeSummary, mappingInstruction] + notices + details).joined(separator: " ")
    }

    private var bridgeSummary: String {
        switch phase {
        case .waitingForInput:
            "MIDI endpoint ready. No S8 input yet. Move a control; if still silent, Stop and check USB."
        case .running:
            "S8 input received. djay MIDI unverified. If missing in Settings → MIDI, Stop then Start S8."
        case .readFailed:
            readFailure ?? "S8 HID read failed."
        default:
            "Starting the S8 bridge…"
        }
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
        guard runID == id, phase == .starting || phase == .waitingForInput || isRunning || phase == .readFailed
        else { return }
        markStopping()
        let reason = (readFailure ?? panelFailure ?? diagnostic).map { " \($0)" } ?? ""
        let message = "The S8 bridge exited with status \(code).\(reason) "
            + "Check the S8 connection and quit any other S8 controller app before trying again."
        Task { await finish(failure: message) }
    }
}

// MARK: - Shutdown and recovery

extension RigHardware {
    private func markStopping() {
        phase = .stopping
        status = "Stopping hardware…"
        if runID != nil {
            onControlEnd?()
        }
    }

    private func waitForFinish() async {
        await withCheckedContinuation { waiters.append($0) }
    }

    private func finish(failure message: String? = nil) async {
        runID = nil
        failure = message
        if let lease, let recoveryState {
            phase = .recovering
            status = "Restoring NIHardwareAgent…"
            failure = await restoreAgent(lease: lease, state: recoveryState, after: message)
        }
        status = failure ?? "Hardware off."
        recoveryState = nil
        lease = nil
        phase = .idle
        let finished = waiters
        waiters.removeAll()
        for waiter in finished {
            waiter.resume()
        }
    }

    private func restoreAgent(lease: RigLease, state: RigSavedState, after message: String?) async -> String? {
        var attemptedRestore = false
        do {
            try preflight.requireNoCompetitor()
            attemptedRestore = true
            try await agent.restore()
            var cleared = state
            cleared.restoreAgent = false
            try lease.save(cleared)
            needsRecovery = false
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
}
