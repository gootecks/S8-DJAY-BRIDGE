import Darwin
import DjaySidebar
import Foundation
import OSLog
import S8Agent

/// A bounded, single-use window. Every deck must remain stationary throughout the attempt.
struct RigTitleRecovery {
    struct Deck: Equatable {
        let generation: UInt64
        let transport: RigDeckReading.StartupTransport
    }

    struct Evidence: Equatable {
        let session: String
        let decks: [Deck]
    }

    enum Blocker: String {
        case focus = "Waiting for djay or DJ Rig to be frontmost to refresh titles."
        case editor = "Waiting for Controller Editor. Save your changes and quit it to refresh titles automatically."
    }

    struct EditorOpen: LocalizedError {
        var errorDescription: String? {
            "Controller Editor is open. Save your changes and quit it to refresh titles."
        }
    }

    static let logger = Logger(subsystem: "com.gootecks.dj-rig", category: "TitleRefresh")
    private static let startupWindow: TimeInterval = 30
    private static let stableInterval: TimeInterval = 1
    private static let maximumPollGap: TimeInterval = 0.75

    private var started: TimeInterval?
    private(set) var receiverLoss: UInt64 = 0
    private var consumed = false
    private var deferred: Evidence?
    private(set) var blocker: Blocker?
    var startupAttempt: Evidence?

    private var evidence: Evidence?
    private var stableSince: TimeInterval = 0
    private var lastSample: TimeInterval = 0

    var waitingForFocus: Bool {
        blocker == .focus
    }

    var waitingForEditor: Bool {
        blocker == .editor
    }

    @MainActor
    static func requireSafeApplications(_ probe: any RigProbing, forwarding: Bool) throws {
        guard RigBridgeOwnership.allowsRefresh(owners: probe.competingOwners(), forwarding: forwarding) else {
            throw RigHardwareError("Title refresh stopped because another controller bridge is running.")
        }
        if probe.isControllerEditorRunning() {
            throw EditorOpen()
        }
        let blockers = probe.blockingApplications()
        if !blockers.isEmpty {
            throw RigHardwareError("Close \(blockers.joined(separator: ", ")) before refreshing titles.")
        }
    }

    mutating func begin(at now: TimeInterval) {
        guard started == nil else { return }
        started = now
    }

    mutating func receiverExited(_ loss: UInt64, at now: TimeInterval, inhibit: Bool) -> Bool {
        guard loss != receiverLoss else { return false }
        self = RigTitleRecovery()
        receiverLoss = loss
        begin(at: now)
        if inhibit {
            consume()
        }
        return true
    }

    func isInStartup(at now: TimeInterval) -> Bool {
        guard let started else { return false }
        return now >= started && now - started < Self.startupWindow
    }

    func isWatching(at now: TimeInterval) -> Bool {
        !consumed && isInStartup(at: now)
    }

    mutating func continueAttempt(at now: TimeInterval) -> Bool {
        guard isInStartup(at: now), now - lastSample <= Self.maximumPollGap else { return false }
        lastSample = now
        return true
    }

    mutating func consume() {
        consumed = true
        evidence = nil
        deferred = nil
        blocker = nil
        startupAttempt = nil
    }

    mutating func deferStartupReceiver(for reason: Blocker = .focus) -> Bool {
        guard let startupAttempt, reason == .focus || receiverLoss == 0 else { return false }
        wait(after: startupAttempt, for: reason)
        self.startupAttempt = nil
        return true
    }

    /// Only a refusal before interacting with djay can return a reserved attempt to the queue.
    mutating func wait(after attempt: Evidence, for reason: Blocker) {
        deferred = attempt
        blocker = reason
        started = nil
        consumed = false
    }

    mutating func updateReceiver(
        _ readout: RigReadout, eligible: Bool, playing: Bool, focused: () -> Bool,
        editorRunning: () -> Bool = { false }, at now: TimeInterval
    ) {
        guard let deferred else {
            if !consumed, playing {
                consume()
            }
            return
        }
        // Retain identity, never permission. Focus starts a new bounded evidence window.
        guard eligible, !playing, started == nil || isInStartup(at: now),
              readout.source?.sessionId == deferred.session, readout.needsSenderRefresh,
              deferred.decks.enumerated().allSatisfy({ index, deck in
                  readout.deckReadings[index + 1]?.loadGeneration == deck.generation
              })
        else {
            consume()
            return
        }
        if waitingForEditor, editorRunning() {
            return
        }
        if focused() {
            blocker = nil
            begin(at: now)
        } else {
            blocker = .focus
            started = nil
            evidence = nil
        }
    }

    mutating func observeStartup(
        _ readout: RigReadout, eligible: Bool, focused: () -> Bool,
        editorRunning: () -> Bool = { false }, at now: TimeInterval
    ) -> Bool {
        guard !consumed || startupAttempt != nil else { return false }
        let playing = readout.playbackDetected
        updateReceiver(
            readout, eligible: eligible, playing: playing, focused: focused, editorRunning: editorRunning, at: now
        )
        guard startupAttempt != nil || isWatching(at: now) else { return false }
        let allowed = eligible && readout.needsSenderRefresh && !playing
        let candidate = allowed ? readout.stoppedStartupEvidence : nil
        if let startupAttempt {
            // A state change after admission is terminal, even if the same evidence returns.
            if startupAttempt != candidate || !continueAttempt(at: now) {
                self.startupAttempt = nil
            }
            return false
        }
        startupAttempt = observe(candidate, at: now)
        return startupAttempt != nil
    }

    mutating func observe(_ candidate: Evidence?, at now: TimeInterval) -> Evidence? {
        guard isWatching(at: now), let candidate else {
            evidence = nil
            return nil
        }
        if evidence != candidate || now - lastSample > Self.maximumPollGap {
            evidence = candidate
            stableSince = now
        }
        lastSample = now
        guard now - stableSince >= Self.stableInterval else { return nil }
        consume()
        return candidate
    }
}

/// An owned receiver replacement or a newly loaded deck can need a fresh OSC snapshot while
/// forwarding. Don't let the sender's own load burst rearm the attempt: require a clean baseline.
struct RigForwardingRecovery {
    private var window = RigTitleRecovery()
    private var cleanSession: String?
    private var generations: [Int: UInt64] = [:]
    private var previousSession: String?
    private var replacement = false
    private var attempt: RigTitleRecovery.Evidence?

    var permitted: Bool {
        attempt != nil
    }

    var waitingForFocus: Bool {
        window.waitingForFocus
    }

    mutating func waitForFocus() -> Bool {
        guard replacement, let attempt else { return false }
        window.wait(after: attempt, for: .focus)
        self.attempt = nil
        return true
    }

    mutating func lostReceiver(after readout: RigReadout, at now: TimeInterval) {
        self = Self()
        guard !readout.playbackDetected else { return }
        previousSession = readout.source?.sessionId
        replacement = true
        window.begin(at: now)
    }

    mutating func observe(
        _ readout: RigReadout, bundled: Bool, at now: TimeInterval, focused: () -> Bool = { true }
    ) -> Bool {
        let playing = readout.playbackDetected
        window.updateReceiver(readout, eligible: bundled, playing: playing, focused: focused, at: now)
        if playing {
            attempt = nil
        }
        guard bundled, let session = readout.source?.sessionId, session != previousSession else {
            attempt = nil
            _ = window.observe(nil, at: now)
            return false
        }
        if let attempt {
            if readout.stoppedStartupEvidence != attempt || !window.continueAttempt(at: now) {
                self.attempt = nil
            }
            return false
        }
        if !readout.needsTitleRecovery, (1 ... 4).allSatisfy({ readout.freshReading($0)?.loadUnknown == false }) {
            cleanSession = session
            for (deck, reading) in readout.deckReadings {
                generations[deck] = reading.loadGeneration
            }
            window.consume()
            replacement = false
            return false
        }
        if session == cleanSession, (1 ... 4).contains(where: { deck in
            guard let prior = generations[deck], let reading = readout.freshReading(deck) else { return false }
            return reading.hasLoadedTrack && reading.loadGeneration > prior && readout.decks[deck]?.title == nil
        }) {
            cleanSession = nil
            guard !playing else { return false }
            window = RigTitleRecovery()
            window.begin(at: now)
        }
        guard replacement || readout.needsTitleRecovery else {
            window.consume()
            return false
        }
        attempt = window.observe(playing ? nil : readout.stoppedStartupEvidence, at: now)
        return permitted
    }

    mutating func finish() {
        attempt = nil
    }
}

extension RigModel {
    var idleForRefresh: Bool {
        canChangeLayout && !hardware.needsRecovery && !retryingService && !showingExample
    }

    var canRefreshTitles: Bool {
        titleRefresh == nil && manualTitleRefreshRefusal == nil
    }

    var manualTitleRefreshRefusal: String? {
        if !idleForRefresh {
            return "Title refresh needs DJ Rig unlocked, the S8 stopped and live mode active."
        }
        if panels.readout.playbackDetected {
            return "Title refresh stopped because deck playback was detected."
        }
        if !panels.readout.isServiceConnected {
            return "Title refresh needs a connection to DJ Rig's djaykit receiver."
        }
        if !panels.readout.needsSenderRefresh {
            return "The receiver no longer reports missing deck data or titles."
        }
        if !panels.readout.hasManualRefreshTrigger {
            return "Waiting for deck frames. Check the affected decks in djay without reloading tracks."
        }
        return nil
    }

    var forwardingEligible: Bool {
        phase == .ready && hardware.isRunning && !isLocked && !showingExample && !retryingService
            && hardware.failure == nil
    }

    func checkTitleRefreshState(forwarding: Bool, forwardingVerified: Bool, startupVerified: Bool) throws {
        if forwarding {
            guard forwardingEligible, forwardingVerified else {
                throw RigHardwareError("Title refresh stopped because live deck evidence changed while forwarding.")
            }
        } else {
            if let refusal = manualTitleRefreshRefusal {
                throw RigHardwareError(refusal)
            }
            if !startupVerified {
                throw RigHardwareError("Automatic title refresh can no longer verify all four decks stopped or empty.")
            }
        }
    }

    func refreshSender(forwarding: Bool, checkState: () throws -> Void) async -> String? {
        let logger = RigTitleRecovery.logger
        var firstSafetyCheck = true
        do {
            logger.notice("Title refresh: verifying receiver owns both local ports")
            guard let receiver = await service.verifiedReceiver() else {
                throw RigHardwareError(
                    "DJ Rig could not verify that its receiver owns both ports. OSC was not changed."
                )
            }
            logger.notice("Title refresh: receiver owns both local ports")
            try await DjayOSCSettings.refresh {
                try Task.checkCancellation()
                guard phase == .ready else { throw RigHardwareError("DJ Rig is no longer ready to refresh titles.") }
                try RigTitleRecovery.requireSafeApplications(RigLiveProbe(), forwarding: forwarding)
                firstSafetyCheck = false
                poll()
                guard service.stillUsesReceiver(receiver) else {
                    throw RigHardwareError("Title refresh stopped because DJ Rig's receiver changed or disconnected.")
                }
                try checkState()
            }
            return nil
        } catch {
            let message: String = switch error {
            case is RigTitleRecovery.EditorOpen where firstSafetyCheck && deferRefresh(.editor, forwarding: forwarding):
                RigTitleRecovery.Blocker.editor.rawValue
            case DjayOSCSettings.Failure.notFrontmost where deferRefresh(.focus, forwarding: forwarding):
                RigTitleRecovery.Blocker.focus.rawValue
            case let failure as DjayOSCSettings.Failure:
                failure.rawValue
            case is CancellationError:
                DjayOSCSettings.Failure.interrupted.rawValue
            default:
                error.localizedDescription
            }
            Self.logTitleRefreshRefusal(error)
            return message
        }
    }

    private static func logTitleRefreshRefusal(_ error: any Error) {
        let reason: String = switch error {
        case is RigTitleRecovery.EditorOpen: "controller-editor"
        case let failure as DjayOSCSettings.Failure: failure.diagnosticCode
        case is CancellationError: "cancelled"
        case is RigHardwareError: "rig-safety"
        default: "unexpected"
        }
        RigTitleRecovery.logger.notice("Title refresh refused: \(reason, privacy: .public)")
    }
}

private extension DjayOSCSettings.Failure {
    var diagnosticCode: String {
        switch self {
        case .access: "access"
        case .application: "application"
        case .menuBar: "menu-bar"
        case .settings: "settings"
        case .advanced: "advanced"
        case .destination: "destination"
        case .notFrontmost: "not-frontmost"
        case .focusChanged: "focus-changed"
        case .interrupted: "interrupted"
        case .restore: "restore"
        }
    }
}

enum RigBridgeOwnership {
    static let name = "s4mk3-hid-midi-bridge"

    @MainActor
    static func allowsRefresh(owners: [String], forwarding: Bool) -> Bool {
        guard forwarding else { return owners.isEmpty }
        guard owners == [name], let executable = Bundle.main.url(forAuxiliaryExecutable: name) else { return false }
        let entries = ProcessTable.entries().filter { ($0.path as NSString).lastPathComponent == name }
        guard entries.count == 1, let bridge = entries.first else { return false }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout.size(ofValue: info))
        guard proc_pidinfo(bridge.pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return false }
        return isOwned(
            path: bridge.path, parent: pid_t(info.pbi_ppid), executable: executable,
            bundle: Bundle.main.bundleURL, pid: getpid()
        )
    }

    static func isOwned(path: String, parent: pid_t, executable: URL, bundle: URL, pid: pid_t) -> Bool {
        parent == pid && path == executable.resolvingSymlinksInPath().path
            && path.hasPrefix(bundle.resolvingSymlinksInPath().path + "/")
    }
}
