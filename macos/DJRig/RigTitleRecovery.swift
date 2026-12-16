import Darwin
import DjaySidebar
import Foundation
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

    private static let startupWindow: TimeInterval = 30
    private static let stableInterval: TimeInterval = 1
    private static let maximumPollGap: TimeInterval = 0.75

    private var started: TimeInterval?
    private(set) var receiverLoss: UInt64 = 0
    private var consumed = false
    private var evidence: Evidence?
    private var stableSince: TimeInterval = 0
    private var lastSample: TimeInterval = 0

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

    mutating func lostReceiver(after readout: RigReadout, at now: TimeInterval) {
        self = Self()
        guard !readout.playbackDetected else { return }
        previousSession = readout.source?.sessionId
        replacement = true
        window.begin(at: now)
    }

    mutating func observe(_ readout: RigReadout, bundled: Bool, at now: TimeInterval) -> Bool {
        if readout.playbackDetected {
            window.consume()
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
            guard !readout.playbackDetected else { return false }
            window = RigTitleRecovery()
            window.begin(at: now)
        }
        guard replacement || readout.needsTitleRecovery else {
            window.consume()
            return false
        }
        attempt = window.observe(readout.stoppedStartupEvidence, at: now)
        return permitted
    }

    mutating func finish() {
        attempt = nil
    }
}

extension RigModel {
    var forwardingEligible: Bool {
        phase == .ready && hardware.isRunning && !isLocked && !showingExample && !retryingService
            && hardware.failure == nil
    }

    func refreshSender(forwarding: Bool, allowed: () -> Bool) async -> String? {
        guard let receiver = await service.verifiedReceiver() else {
            return "DJ Rig could not verify that its receiver owns both ports. OSC was not changed."
        }
        do {
            try await DjayOSCSettings.refresh {
                guard !Task.isCancelled, phase == .ready else { return false }
                let probe = RigLiveProbe()
                guard RigBridgeOwnership.allowsRefresh(owners: probe.competingOwners(), forwarding: forwarding),
                      probe.blockingApplications().isEmpty,
                      !probe.isControllerEditorRunning() else { return false }
                poll()
                return service.stillUsesReceiver(receiver) && allowed()
            }
            return nil
        } catch let failure as DjayOSCSettings.Failure {
            return failure.rawValue
        } catch {
            return error.localizedDescription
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
