// Offline #160 evidence classifier. No AX, load command, MIDI or retry.
// Build with swiftc -parse-as-library; run the resulting binary with JSON on stdin.
import Foundation

private struct Recording: Decodable, Equatable {
    // SHA-256 of the canonical local file URL and of the file bytes,
    // respectively. The proof reporter needs neither URL nor metadata.
    let locator: String
    let content: String

    var valid: Bool {
        [locator, content].allSatisfy {
            $0.utf8.count == 64 && $0.utf8.allSatisfy { (48 ... 57).contains($0) || (97 ... 102).contains($0) }
        }
    }
}

private struct Selection: Decodable, Equatable {
    enum Source: String, Decodable {
        case myCollection, playlists, myFiles, localFile, localMusic, appleMusic, soundCloud, queue, match, liveSearch

        var supportsLocalFileProof: Bool {
            self == .myCollection || self == .myFiles || self == .localFile
        }
    }

    let source: Source?
    let scope: String
    let revision: String?
    let occurrence: String
    let recording: Recording

    var hasBoundRecording: Bool {
        !scope.isEmpty && !occurrence.isEmpty && recording.valid
    }
}

private struct Focus: Decodable, Equatable {
    let pid: Int32
    let window: String
    /// A caller must invalidate this witness on any focus transition, not just
    /// on observing a different element after the transition.
    let epoch: String

    var valid: Bool {
        pid > 0 && !window.isEmpty && !epoch.isEmpty
    }
}

private struct Check: Decodable {
    enum Occupancy: String, Decodable { case empty, occupied, playing, unknown }

    let selection: Selection?
    let focus: Focus?
    let layout: String?
    let deck: Int?
    let visible: Bool?
    let occupancy: Occupancy?
    let pause: Bool?
    let protect: Bool?
    let sourceAvailable: Bool?
    let readableFile: Bool?
    let deckAState: String?
    let deckCState: String?
    let deckDState: String?
}

/// Capture at the last safe point before release, separately from the baseline
/// snapshots. The offline classifier checks consistency, not provenance.
private struct Handoff: Decodable {
    struct Observer: Decodable {
        let id: String?
        let armedBeforeDispatch: Bool?
        let deadlineMilliseconds: UInt64?

        var ready: Bool {
            id?.isEmpty == false && armedBeforeDispatch == true && (deadlineMilliseconds ?? 0) > 0
        }
    }

    let selection: Selection?
    let focus: Focus?
    let focusUninterrupted: Bool?
    let payload: Recording?
    // True only when an independent read resolved the actual drag data to one file.
    let payloadIndependent: Bool?
    let targetDeck: Int?
    let targetVisible: Bool?
    // Verify the actual safe drop receiver through release; a point hit is not evidence.
    let receiverVerified: Bool?
    let observer: Observer?

    func blockers(for current: Check) -> [String] {
        var reasons: [String] = []
        if selection != current.selection {
            reasons.append("handoff_selection_unverified")
        }
        if focusUninterrupted != true || focus != current.focus {
            reasons.append("handoff_focus_unverified")
        }
        if payloadIndependent != true || payload != current.selection?.recording {
            reasons.append("handoff_payload_unverified")
        }
        if receiverVerified != true || targetVisible != true || targetDeck != current.deck {
            reasons.append("handoff_receiver_unverified")
        }
        if observer?.ready != true {
            reasons.append("handoff_observer_unverified")
        }
        return reasons
    }
}

private struct Request: Decodable {
    let confirmed: Check?
    let current: Check
    let handoff: Handoff?
    let outcome: Outcome?

    func baselineBlockers() -> [String] {
        var reasons = changedWitnesses()

        func require(_ reason: String, _ satisfied: (Check) -> Bool) {
            if !satisfied(current) || confirmed.map(satisfied) == false {
                reasons.append(reason)
            }
        }

        require("local_source_unverified") { $0.selection?.source?.supportsLocalFileProof == true }
        require("source_unavailable_or_unverified") { $0.sourceAvailable == true }
        require("exact_selection_unverified") { $0.selection?.hasBoundRecording == true }
        require("result_revision_unverified") { $0.selection?.revision?.isEmpty == false }
        require("focus_unverified") { $0.focus?.valid == true }
        require("two_deck_layout_required") { $0.layout == "twoDecks" }
        require("visible_deck_b_required") { $0.deck == 2 && $0.visible == true }
        require("empty_target_unverified") { $0.occupancy == .empty }
        require("pause_and_protect_required") { $0.pause == true && $0.protect == true }
        require("file_unavailable_or_unverified") { $0.readableFile == true }
        require("deck_a_baseline_unverified") { $0.deckAState?.isEmpty == false }
        require("deck_c_baseline_unverified") { $0.deckCState?.isEmpty == false }
        require("deck_d_baseline_unverified") { $0.deckDState?.isEmpty == false }
        return reasons
    }

    private func changedWitnesses() -> [String] {
        guard let confirmed else {
            return ["confirmation_missing"]
        }
        var reasons: [String] = []
        if current.selection != confirmed.selection {
            reasons.append("selection_changed")
        }
        if current.focus != confirmed.focus {
            reasons.append("focus_changed")
        }
        if current.deck != confirmed.deck {
            reasons.append("deck_changed")
        }
        if current.deckAState != confirmed.deckAState {
            reasons.append("deck_a_changed")
        }
        if current.deckCState != confirmed.deckCState {
            reasons.append("deck_c_changed")
        }
        if current.deckDState != confirmed.deckDState {
            reasons.append("deck_d_changed")
        }
        return reasons
    }
}

private struct Outcome: Decodable {
    enum Status: String, Decodable { case observed, failed, timedOut, serviceLost }

    /// Receipt from a new, rejected Info artwork drag on the observed deck.
    struct Artwork: Decodable {
        let deck: Int
        let recording: Recording
        let sequence: Int
        let before: Int
        let after: Int
        let itemCount: Int
        let rejectedDrop: Bool
        let focusUninterrupted: Bool

        func verifies(_ prepared: Check) -> Bool {
            deck == prepared.deck && recording == prepared.selection?.recording &&
                sequence > 0 && before >= 0 && after > before &&
                itemCount == 1 && rejectedDrop && focusUninterrupted
        }
    }

    let status: Status
    let observerID: String?
    let dispatchCount: Int?
    let deck: Int?
    let artwork: Artwork?
    let deckAState: String?
    let deckCState: String?
    let deckDState: String?
    let paused: Bool?
    // Duration from dispatch through the paused-deck observation and artwork receipt.
    let elapsedMilliseconds: UInt64?
    let deadlineMilliseconds: UInt64?

    func verdict(for prepared: Check, observer: Handoff.Observer) -> String {
        guard dispatchCount == 1, observerID == observer.id else {
            return "uncertain_do_not_retry"
        }
        switch status {
        case .failed: return "failed_do_not_retry"
        case .timedOut, .serviceLost: return "uncertain_do_not_retry"
        case .observed:
            guard let elapsedMilliseconds, let deadlineMilliseconds,
                  deadlineMilliseconds == observer.deadlineMilliseconds,
                  elapsedMilliseconds < deadlineMilliseconds
            else {
                return "uncertain_do_not_retry"
            }
            let verified = deck == prepared.deck && paused == true && artwork?.verifies(prepared) == true &&
                deckAState == prepared.deckAState && deckCState == prepared.deckCState &&
                deckDState == prepared.deckDState
            return verified ? "verified" : "uncertain_do_not_retry"
        }
    }
}

@main
private enum Proof {
    static func main() {
        guard CommandLine.arguments.count == 1 else {
            print("refused: provide JSON on stdin; this tool cannot dispatch")
            exit(2)
        }
        let input = FileHandle.standardInput.readDataToEndOfFile()
        guard let request = try? JSONDecoder().decode(Request.self, from: input) else {
            print("refused: invalid_evidence")
            exit(2)
        }
        let blockers = request.baselineBlockers()
        if let outcome = request.outcome {
            // Never describe an attempted load as a refusal before dispatch.
            guard blockers.isEmpty, let handoff = request.handoff,
                  handoff.blockers(for: request.current).isEmpty, let observer = handoff.observer
            else {
                print("uncertain_do_not_retry")
                exit(3)
            }
            let result = outcome.verdict(for: request.current, observer: observer)
            print(result)
            exit(result == "verified" ? 0 : 3)
        }
        let reasons = blockers.isEmpty
            ? request.handoff?.blockers(for: request.current) ?? ["handoff_missing"]
            : blockers
        guard reasons.isEmpty else {
            print("refused: " + reasons.joined(separator: ", "))
            exit(2)
        }
        print("eligible_for_attended_proof_only")
    }
}
