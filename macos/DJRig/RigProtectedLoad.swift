import Foundation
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
        let recordingID: String
        let url: URL
        let fileStamp: ProofFileStamp
    }

    enum Refusal: String, Error {
        case changed = "list or target changed"
        case noSelection = "no displayed selection"
        case sourceUnverified = "source is browse only"
        case sourceStale = "library is not current"
        case identityUnverified = "local file identity unverified"
        case targetUnverified = "target visibility unverified"
        case deckStale = "no fresh deck evidence"
        case playing = "target is playing"
        case occupied = "target is occupied"
        case focusChanged = "djay focus unverified or changed"
        case screenRecordingMissing = "allow Screen Recording for DJ Rig"
        case controlNotAllowed = "allow DJ Rig to control djay"
        case eventsNotAllowed = "allow DJ Rig to override system protections"
        case protectionUnverified = "check djay Pause and Protect"
        case busy = "another load is in progress"
        case timedOut = "timed out before release"
        case unconfirmed = "load unconfirmed — check djay before pressing again"
    }

    struct RefusedLoad: Equatable {
        let deck: Int
        let reason: Refusal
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
    var refusedLoad: RefusedLoad?

    mutating func invalidate() {
        revision &+= 1
        refusedLoad = nil
    }

    mutating func forgetSubmission() {
        invalidate()
        submitted = nil
    }

    mutating func submit(_ selection: Selection?, track: BrowserTrack? = nil) {
        guard submitted?.revision != revision || submitted?.selection != selection || submitted?.track != track else {
            return
        }
        submitted = Submission(revision: revision, selection: selection, track: track,
                               fileStamp: track?.localRecording.flatMap(ProofFileStamp.init))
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
    /// Records the inputs handed to the panel output path; desktop previews never call this.
    func submitLoadContext(_ input: RigPageInput, on side: PanelSide) {
        guard browseRoute.owns(side), input.page.showsList else {
            if protectedLoads[side] != nil {
                protectedLoads[side]?.forgetSubmission()
            }
            return
        }
        let browser = browser(side)
        let selection = RigProtectedLoad.Selection(page: input.page, source: browser.source, list: input.list,
                                                   deck: input.deck.deck)
        let track = selection.flatMap { browser.displayedLocalTrack(occurrence: $0.occurrence, on: $0.deck) }
        protectedLoads[side, default: RigProtectedLoad()].submit(selection, track: track)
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
              ProofFileStamp(url) == stamp, let browseLoader, let browseReadout
        else {
            setLoadRefusal(.identityUnverified, deck: deck, on: side)
            return
        }
        let request = RigProtectedLoad.Request(selection: selection, revision: load.revision,
                                               recordingID: track.id, url: url, fileStamp: stamp)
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
        guard page == .browser, !expanded, browser.allowsProtectedSource(on: deck) else { return .sourceUnverified }
        return browser.loadState == .ready ? nil : .sourceStale
    }

    private func targetRefusal(_ deck: Int, on side: PanelSide) -> RigProtectedLoad.Refusal? {
        guard side.workspaceDecks.contains(deck), pinnedDeck(side) != nil || isFollowing(side) else {
            return .targetUnverified
        }
        guard let readout = browseReadout?(), let reading = readout.freshReading(deck), !reading.loadUnknown else {
            return .deckStale
        }
        if reading.observedPlaying == true || readout.decks[deck]?.playing == true {
            return .playing
        }
        return reading.hasLoadedTrack ? .occupied : nil
    }
}
