import Foundation

/// A cold start or an owned receiver exit opens one short window. Neither permits a refresh in a set.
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
