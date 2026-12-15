// Offline #160 evidence classifier. No AX, load command, MIDI or retry.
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
        case myCollection, playlists, myFiles, localMusic, appleMusic, soundCloud, queue, match, liveSearch

        var supportsLocalFileProof: Bool {
            self == .myCollection || self == .myFiles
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
}

private struct Request: Decodable {
    let confirmed: Check?
    let current: Check
    let outcome: Outcome?

    func blockers() -> [String] {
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
        return reasons
    }
}

private struct Outcome: Decodable {
    enum Status: String, Decodable { case observed, failed, timedOut, serviceLost }

    let status: Status
    let deck: Int?
    let recording: Recording?
    let deckAState: String?
    let paused: Bool?
    let elapsedMilliseconds: UInt64?
    let deadlineMilliseconds: UInt64?

    func verdict(for prepared: Check) -> String {
        switch status {
        case .failed: return "failed_do_not_retry"
        case .timedOut, .serviceLost: return "uncertain_do_not_retry"
        case .observed:
            guard let elapsedMilliseconds, let deadlineMilliseconds, elapsedMilliseconds < deadlineMilliseconds else {
                return "uncertain_do_not_retry"
            }
            let verified = deck == prepared.deck && recording == prepared.selection?.recording &&
                deckAState == prepared.deckAState && paused == true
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
        let blockers = request.blockers()
        guard blockers.isEmpty else {
            print("refused: " + blockers.joined(separator: ", "))
            exit(2)
        }
        guard let outcome = request.outcome else {
            print("eligible_for_attended_proof_only")
            return
        }
        let result = outcome.verdict(for: request.current)
        print(result)
        if result != "verified" {
            exit(3)
        }
    }
}
