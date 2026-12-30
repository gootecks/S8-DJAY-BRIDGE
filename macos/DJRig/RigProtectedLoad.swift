import Foundation
import os
import S8Views

/// Binds a native Browse press to the list snapshot last submitted for this panel.
/// A submission is not acknowledgment from the S8, and a row title is not file proof.
struct RigProtectedLoad {
    struct Selection: Equatable {
        let page: RigPage
        let source: BrowserSource?
        let occurrence: String
        let deck: Int

        init?(page: RigPage, source: BrowserSource?, list: RigList?, deck: Int) {
            guard let list, let index = list.selection, list.rows.indices.contains(index),
                  !list.rows[index].id.isEmpty else { return nil }
            self.page = page
            self.source = page == .browser ? source : nil
            occurrence = list.rows[index].id
            self.deck = deck
        }
    }

    struct Request: Equatable {
        let selection: Selection
        let revision: UInt64
        let track: BrowserTrack
        var recordingID: String {
            track.id
        }

        let url: URL
        let fileStamp: ProofFileStamp
    }

    enum PeerProblem: Equatable {
        case stale, emptyPlaying, playUnobserved, identityUnknown, positionUnknown, changed

        var guidance: (message: String, recovery: String?) {
            switch self {
            case .stale: ("Live data missing.", "Restore the djay feed off-air.")
            case .emptyPlaying: ("Play status conflicts.", "Check the deck in djay off-air.")
            case .playUnobserved: ("Play state unknown.", "Eject and reload off-air.")
            case .identityUnknown: ("Track unknown.", "Reload it off-air.")
            case .positionUnknown: ("Track position unknown.", "Restore the djay feed off-air.")
            case .changed: ("Load or playback changed. Wait for the deck to settle.", nil)
            }
        }
    }

    enum FocusField: String {
        case search = "djay Search has focus"
        case otherList = "another djay list has focus"
        case otherWindow = "the djay main window lost focus"
        case otherApp = "djay is not in front"
        case otherControl = "another djay control has focus"
    }

    enum Refusal: Error, Equatable {
        case changed, noSelection, sourceUnverified, sourceStale, identityUnverified
        case targetUnverified, targetNotPinned, targetNotEmpty, libraryExpanded, panelExpanded
        case restartUnknown(String)
        case peer(Int, PeerProblem)
        case selectionMismatch(expected: String, actual: String?)
        case selectionAmbiguous(String)
        case bridgeUnavailable, deckStale, playing, occupied
        case focusChanged, focusElsewhere(FocusField), controlNotAllowed, busy, timedOut, unconfirmed
    }

    struct RefusedLoad: Equatable {
        private static let logger = Logger(subsystem: "com.gootecks.dj-rig", category: "ProtectedLoad")

        let deck: Int
        let reason: Refusal

        private var target: String {
            "Deck \(deckLetter(deck))"
        }

        private static let recoverUnknown = "Off-air, load and eject a test track on each empty deck."

        private var message: String {
            switch reason {
            case .changed: return "\(target): List or deck changed. Turn Browse to reselect the track."
            case .noSelection: return "\(target): No track selected. Turn Browse to choose a track."
            case .sourceUnverified: return "\(target): Browse-only list. Switch to BROWSE → Library."
            case .sourceStale: return "\(target): Library is out of date. Choose Reload library."
            case .identityUnverified: return "\(target): Can't verify this file. Choose a different local track."
            case .targetUnverified: return "\(target) isn't visible to DJ Rig. Show Four Decks in djay."
            case .targetNotPinned: return "\(target) isn't set for this panel. Pin an empty deck on this side."
            case .targetNotEmpty: return "\(target) isn't confirmed empty. Check the deck in djay before retrying."
            case .libraryExpanded:
                return "\(target): djay's library is expanded and hides the decks. " +
                    "Press Enter (or the collapse button) in djay, then load again."
            case .panelExpanded: return "\(target): Close DJ Rig's expanded Browse panel before loading."
            case let .restartUnknown(decks): return "\(target): \(decks) unknown since restart."
            case let .peer(peer, problem):
                return "\(target) blocked by Deck \(deckLetter(peer)): \(problem.guidance.message)"
            case let .selectionMismatch(expected, actual):
                let selected = actual.map { "djay has \(Self.quotedTitle($0)) selected." }
                    ?? "No selected djay track verified."
                return "\(target): \(selected) Click \(Self.quotedTitle(expected)) in djay."
            case let .selectionAmbiguous(expected):
                return "\(target): Multiple djay rows match \(Self.quotedTitle(expected)). " +
                    "Choose a different local track."
            case .bridgeUnavailable: return "\(target): Browse load unavailable. Start S8 with r9 and DJ Rig Browse."
            case .deckStale: return "\(target): Live data missing."
            case .playing: return "\(target) is playing. Pin an empty deck."
            case .occupied: return "\(target) already has a track. Eject it in djay or pin another deck."
            case .focusChanged:
                return "\(target): Main library focus not verified. Click the track in djay's main list."
            case let .focusElsewhere(field):
                return "\(target): \(field.rawValue). Click the track in djay's main list."
            case .controlNotAllowed: return "\(target): Allow DJ Rig to control djay in Privacy & Security."
            case .busy: return "\(target): Another load is in progress. Wait for it to finish."
            case .timedOut: return "\(target): Load check timed out before sending. Press Browse again."
            case .unconfirmed: return "\(target) load unconfirmed. Check the deck in djay before pressing again."
            }
        }

        private var recovery: String? {
            switch reason {
            case .restartUnknown: Self.recoverUnknown
            case let .peer(_, problem): problem.guidance.recovery
            case .deckStale: "Restore the djay feed off-air."
            default: nil
            }
        }

        @MainActor
        func presentedList(_ list: RigList, readout: Readout?) -> RigList {
            let status = liveStatus(readout: readout)
            return RigList(source: list.source, rows: list.rows, selection: list.selection,
                           message: status.message, recovery: status.recovery)
        }

        @MainActor
        private func liveStatus(readout: Readout?) -> (message: String, recovery: String?) {
            switch reason {
            case .deckStale, .peer(_, .stale), .restartUnknown: break
            default: return (message, recovery)
            }
            guard let readout else { return (message, recovery) }
            do throws(Refusal) {
                // Re-evaluate deck evidence only; this does not validate or retry the load.
                _ = try ProofPeers(deck: deck, readout: readout)
                return ("\(target): Previous load refused. No load was sent.", nil)
            } catch {
                if case let .restartUnknown(decks) = error {
                    switch reason {
                    case .restartUnknown: break
                    default: return ("\(target): \(decks) state unknown.", Self.recoverUnknown)
                    }
                }
                let current = Self(deck: deck, reason: error)
                return (current.message, current.recovery)
            }
        }

        private static func quotedTitle(_ title: String) -> String {
            let words = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            let prefix = words.prefix(40)
            return "“\(prefix)\(prefix.endIndex == words.endIndex ? "" : "…")”"
        }

        var logLine: String {
            // Track titles belong on the private panel, not in persistent unified logs.
            let detail = switch reason {
            case .selectionMismatch(_, nil): "\(target): No selected djay track verified."
            case .selectionMismatch: "\(target): Selected djay row does not match."
            case .selectionAmbiguous: "\(target): Multiple djay rows match."
            case .deckStale: "\(message) Restore the djay feed."
            default: recovery.map { "\(message) \($0)" } ?? message
            }
            // An unconfirmed load may already be in djay, so it is not reported as refused.
            if case .unconfirmed = reason {
                return "Load unconfirmed: \(detail)"
            }
            return "Load refused: \(detail)"
        }

        static func log(_ refusal: Self) {
            logger.error("\(refusal.logLine, privacy: .public)")
        }
    }

    typealias Readout = @MainActor () -> RigReadout?
    typealias Context = @MainActor () -> Bool
    typealias Loader = @MainActor (Request, @escaping Readout, @escaping Context) async -> Refusal?

    private struct Submission {
        let revision: UInt64
        let selection: Selection?
        let track: BrowserTrack?
        let fileStamp: ProofFileStamp?
    }

    private(set) var revision: UInt64 = 0
    private var submitted: Submission?
    var hasCurrentSubmission: Bool {
        submitted?.revision == revision
    }

    var refusedLoad: RefusedLoad?

    mutating func invalidate() {
        revision &+= 1
        refusedLoad = nil
    }

    mutating func forgetSubmission() {
        invalidate()
        submitted = nil
    }

    @discardableResult
    mutating func submit(_ selection: Selection?, track: BrowserTrack? = nil) -> Bool {
        guard !hasCurrentSubmission || submitted?.selection != selection || submitted?.track != track else {
            return false
        }
        submitted = Submission(revision: revision, selection: selection, track: track,
                               fileStamp: track?.localRecording.flatMap(ProofFileStamp.init))
        return true
    }

    var submittedFile: ProofFileStamp? {
        submitted?.fileStamp
    }

    func selectionRefusal(for current: Selection?, track: BrowserTrack? = nil) -> Refusal? {
        guard let submitted else { return .noSelection }
        guard submitted.revision == revision, submitted.selection == current, submitted.track == track else {
            return .changed
        }
        return current == nil ? .noSelection : nil
    }
}

extension RigWorkspace {
    func configureBrowse(_ browse: ProofBrowse) {
        browseLoader = browse.load
        browseSelection = browse.select
    }

    func clearLoadSubmissions() {
        if protectedLoads.values.contains(where: { $0.refusedLoad != nil }) {
            objectWillChange.send()
        }
        for side in [PanelSide.left, .right] {
            browseSelection?(nil, side)
            protectedLoads[side]?.forgetSubmission()
        }
    }

    /// Records the inputs handed to the panel output path; desktop previews never call this.
    func submitLoadContext(_ input: RigPageInput, on side: PanelSide, frameChanged: Bool = true) {
        guard browseRoute.owns(side), input.page.showsList else {
            if frameChanged, protectedLoads[side] != nil {
                browseSelection?(nil, side)
                protectedLoads[side]?.forgetSubmission()
            }
            return
        }
        guard frameChanged || protectedLoads[side]?.hasCurrentSubmission != true else { return }
        let browser = browser(side)
        let selection = RigProtectedLoad.Selection(page: input.page, source: browser.source, list: input.list,
                                                   deck: input.deck.deck)
        let track = selection.flatMap { browser.displayedLocalTrack(occurrence: $0.occurrence, on: $0.deck) }
        let changed = protectedLoads[side, default: RigProtectedLoad()].submit(selection, track: track)
        if changed, browseLoad == nil {
            browseSelection?(!linked && !expanded && input.page == .browser ? track : nil, side)
        }
    }

    func requestProtectedLoad(on side: PanelSide) {
        let browser = browser(side)
        let page = page(side)
        let deck = deck(side)
        let selection = RigProtectedLoad.Selection(page: page, source: browser.source, list: browser.list(for: page),
                                                   deck: deck)
        let track = selection.flatMap { browser.displayedLocalTrack(occurrence: $0.occurrence, on: $0.deck) }
        let load = protectedLoads[side, default: RigProtectedLoad()]
        let refusal = load.selectionRefusal(for: selection, track: track)
            ?? sourceRefusal(browser, page: page, deck: deck)
            ?? targetRefusal(deck, on: side)
        if let refusal {
            setLoadRefusal(refusal, deck: deck, on: side)
            return
        }
        guard browseLoad == nil else {
            setLoadRefusal(.busy, deck: deck, on: side)
            return
        }
        guard let selection, let track, let url = track.localRecording, let stamp = load.submittedFile,
              ProofFileStamp(url) == stamp, let browseLoader, let browseReadout,
              ProofIdentity.unique(track, in: browser.catalog.tracks)
        else {
            setLoadRefusal(.identityUnverified, deck: deck, on: side)
            return
        }
        let request = RigProtectedLoad.Request(selection: selection, revision: load.revision,
                                               track: track, url: url, fileStamp: stamp)
        setLoadRefusal(nil, deck: deck, on: side)
        browseLoad = Task { [weak self] in
            guard let self else { return }
            let refusal = await browseLoader(request, browseReadout) {
                self.loadContextMatches(request, on: side)
            }
            browseLoad = nil
            if let refusal {
                setLoadRefusal(refusal, deck: request.selection.deck, on: side)
            } else if loadContextMatches(request, on: side) {
                nextUp.stagedAnnouncements[deck] = selection.source == .library ? nil : request.recordingID
                show(.deck, on: side)
            } else {
                setLoadRefusal(.unconfirmed, deck: request.selection.deck, on: side)
            }
        }
    }

    private func setLoadRefusal(_ refusal: RigProtectedLoad.Refusal?, deck: Int, on side: PanelSide) {
        let refusedLoad = refusal.map { RigProtectedLoad.RefusedLoad(deck: deck, reason: $0) }
        if let refusedLoad {
            browseRefusalLog(refusedLoad)
        }
        guard protectedLoads[side]?.refusedLoad != refusedLoad else { return }
        objectWillChange.send()
        protectedLoads[side, default: RigProtectedLoad()].refusedLoad = refusedLoad
    }

    private func loadContextMatches(_ request: RigProtectedLoad.Request, on side: PanelSide) -> Bool {
        let browser = browser(side)
        let target = request.selection.deck
        guard browseRoute.owns(side), !linked, !expanded, page(side) == .browser, deck(side) == target,
              browser.source == request.selection.source, let load = protectedLoads[side],
              load.revision == request.revision,
              let track = browser.displayedLocalTrack(occurrence: request.selection.occurrence, on: target)
        else { return false }
        return track.id == request.recordingID && track.localRecording == request.url &&
            load.selectionRefusal(for: request.selection, track: track) == nil
    }

    private func sourceRefusal(_ browser: RigBrowser, page: RigPage, deck: Int) -> RigProtectedLoad.Refusal? {
        if expanded {
            return .panelExpanded
        }
        guard page == .browser, browser.allowsProtectedSource(on: deck) else { return .sourceUnverified }
        return browser.loadState == .ready ? nil : .sourceStale
    }

    private func targetRefusal(_ deck: Int, on side: PanelSide) -> RigProtectedLoad.Refusal? {
        guard side.workspaceDecks.contains(deck), pinnedDeck(side) != nil || isFollowing(side) else {
            return .targetNotPinned
        }
        let snapshot = browseReadout?()
        let unknown = ProofPeers.unknownDecks(snapshot)
        if !unknown.isEmpty {
            return .restartUnknown(unknown)
        }
        guard let readout = snapshot, let reading = readout.freshReading(deck), !reading.loadUnknown else {
            return .deckStale
        }
        if reading.observedPlaying == true || readout.decks[deck]?.playing == true {
            return .playing
        }
        return reading.hasLoadedTrack ? .occupied : nil
    }
}
