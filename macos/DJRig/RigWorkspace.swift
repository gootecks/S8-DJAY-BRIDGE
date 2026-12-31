import Combine
import Foundation
import S8Views

private struct RigWorkspaceExpansion {
    let overlays: [PanelSide: RigPage?]
    let left: RigBrowser.Navigation
    let right: RigBrowser.Navigation
}

/// Per-panel page, deck and overlay state, kept separate for the left (A/C) and right (B/D) panels.
///
/// The displayed deck follows the physical selector unless pinned. The displayed page is, in order:
/// the temporary overlay, the pinned page, the page remembered for the displayed deck, a matching
/// transport rule, then Deck.
/// Nothing here loads a track or sends a hardware command.
@MainActor
final class RigWorkspace: ObservableObject {
    static let browseRouteKey = "DJRig.browseRoute"
    /// Legacy key holding a bare base layout; read once as a fallback for `documentKey`.
    static let layoutKey = "DJRig.pageLayout"
    static let documentKey = "DJRig.layoutDocument"
    static let pinKeys: [PanelSide: String] = [.left: "DJRig.workspace.leftPin", .right: "DJRig.workspace.rightPin"]
    /// The page shown with no explicit choice or eligible rule.
    static let defaultPage = RigPage.deck

    let left: RigBrowser
    let right: RigBrowser
    let waveforms: RigWaveforms
    weak var preflight: RigPreflightMonitor?
    weak var audience: AudienceManager? {
        didSet {
            if oldValue !== audience {
                resetAudienceEncoders()
            }
        }
    }

    var audienceControlOverrides: ((PanelSide, RigPage) -> RigAudienceStatus.Overrides)?
    var audienceEncoders: [PanelSide: [Int: RigAudienceEncoder]] = [:]
    @Published var practice: PracticePresentation?

    @Published private(set) var surfaces: [PanelSide: Surface] = [
        .left: Surface(physical: 1), .right: Surface(physical: 2)
    ] {
        didSet { syncBrowsers() }
    }

    @Published private(set) var linked = false
    /// The explicit Coach mix pair, A/B unless chosen otherwise. Independent of any deck pin or selector.
    @Published private(set) var coachPair = (left: 1, right: 2)
    @Published var layoutDocument = RigLayoutDocument(name: "My layout", layout: .standard) {
        didSet {
            guard !layoutDocument.hasSameBase(as: oldValue) else { return }
            syncBrowsers()
            if let data = try? layoutDocument.exported() {
                defaults.set(data, forKey: Self.documentKey)
            }
        }
    }

    @Published var browseRoute: RigBrowseRoute = .none {
        didSet {
            guard browseRoute != oldValue else { return }
            defaults.set(browseRoute.rawValue, forKey: Self.browseRouteKey)
            clearLoadSubmissions()
            for side in [PanelSide.left, .right] where oldValue.owns(side) {
                setPressed(false, on: side)
            }
        }
    }

    private let defaults: UserDefaults
    private(set) var observedReadout: RigReadout?
    var protectedLoads: [PanelSide: RigProtectedLoad] = [:]
    var browseLoader: RigProtectedLoad.Loader?
    var browseSelection: ((BrowserTrack?, PanelSide) -> Void)?
    var browseReadout: RigProtectedLoad.Readout?
    var browseRefusalLog: (RigProtectedLoad.RefusedLoad) -> Void = RigProtectedLoad.RefusedLoad.log
    var browseLoad: Task<Void, Never>?
    let nextUp: RigNextUp
    private var nextUpLoaded: Set<String> = []
    private var waveformRevisions: (left: UInt64?, right: UInt64?) = (nil, nil)
    private var active = true
    private var savedExpansion: RigWorkspaceExpansion?
    private var forwarding: [AnyCancellable] = []

    init(
        defaults: UserDefaults = .standard, left: RigBrowser? = nil, right: RigBrowser? = nil,
        waveforms: RigWaveforms? = nil, nextUp: RigNextUp? = nil
    ) {
        self.defaults = defaults
        self.left = left ?? RigBrowser()
        self.right = right ?? RigBrowser()
        self.waveforms = waveforms ?? RigWaveforms()
        self.nextUp = nextUp ?? RigNextUp()
        browseRoute = defaults.string(forKey: Self.browseRouteKey).flatMap(RigBrowseRoute.init(rawValue:)) ?? .none
        if let stored = Self.storedDocument(in: defaults) {
            layoutDocument = stored
        }
        for side in [PanelSide.left, .right] {
            let stored = Self.pinKeys[side].map { defaults.integer(forKey: $0) }
            if let stored, side.workspaceDecks.contains(stored) {
                update(side) { $0.pinnedDeck = stored }
            }
        }
        forwarding = [PanelSide.left, .right].map { side in
            browser(side).objectWillChange.sink { [weak self] _ in
                self?.protectedLoads[side]?.invalidate()
                self?.objectWillChange.send()
            }
        }
        self.nextUp.didRead = { [weak self] in self?.presentNextUp() }
        syncBrowsers()
    }

    // MARK: Deck selection

    /// Physical A/C or B/D selector. Always safe: it only moves the followed deck.
    func physical(_ deck: Int, on side: PanelSide) {
        let current = surface(side)
        guard side.workspaceDecks.contains(deck), current.physical != deck || !current.reported else { return }
        update(side) {
            $0.physical = deck
            $0.reported = true
        }
    }

    func coachDeck(_ side: PanelSide) -> Int {
        side == .left ? coachPair.left : coachPair.right
    }

    /// Explicit choice of the mix pair Coach describes: one deck from each side.
    func setCoachPair(left: Int, right: Int) {
        guard PanelSide.left.workspaceDecks.contains(left), PanelSide.right.workspaceDecks.contains(right) else {
            return
        }
        coachPair = (left, right)
    }

    /// Explicit choice from the app. Pins the panel to the deck until `unpinDeck`.
    func select(_ deck: Int, on side: PanelSide) {
        guard side.workspaceDecks.contains(deck), surface(side).pinnedDeck != deck else { return }
        update(side) { $0.pinnedDeck = deck }
        persistPin(side)
    }

    func unpinDeck(on side: PanelSide) {
        guard surface(side).pinnedDeck != nil else { return }
        update(side) { $0.pinnedDeck = nil }
        persistPin(side)
    }

    // MARK: Pages

    /// Clears the displayed deck's remembered page. An overlay still owns the panel until dismissed.
    func useAutomaticPage(on side: PanelSide) {
        guard pinnedPage(side) == nil, !isAutomatic(side) else { return }
        let deck = deck(side)
        update(side) { $0.pages.removeValue(forKey: deck) }
    }

    /// Explicit page choice: dismisses an overlay, and ends an expansion by restoring both contexts first.
    func show(_ page: RigPage, on side: PanelSide) {
        dismissPractice(on: side)
        if linked {
            dismissPractice(on: side.workspaceOpposite)
        }
        restore()
        place(page, on: side)
        if linked {
            place(page, on: side.workspaceOpposite)
        }
    }

    func setPagePinned(_ pinned: Bool, on side: PanelSide) {
        let current = surface(side)
        if pinned, current.pinnedPage == nil {
            update(side) { $0.pinnedPage = basePage(side) }
        } else if !pinned, let page = current.pinnedPage {
            update(side) {
                $0.pinnedPage = nil
                $0.pages[current.pinnedDeck ?? current.physical] = page
            }
        }
    }

    /// Opt-in: a page choice on one panel also applies to the other. Decks stay independent.
    func setLinked(_ linked: Bool) {
        guard linked != self.linked else { return }
        clearLoadSubmissions()
        resetAudienceEncoders()
        self.linked = linked
    }

    // MARK: Overlay

    var expanded: Bool {
        savedExpansion != nil
    }

    /// Temporary page above the base page. A pinned page refuses automatic overlays.
    @discardableResult
    func overlay(_ page: RigPage, on side: PanelSide, automatic: Bool = false) -> Bool {
        if automatic, surface(side).pinnedPage != nil {
            return false
        }
        update(side) { $0.overlay = page }
        return true
    }

    /// Dismisses the overlay on `side`; during an expansion restores both panels.
    func close(_ side: PanelSide) {
        dismissPractice(on: side)
        if protectedLoads[side]?.refusedLoad != nil {
            objectWillChange.send()
            protectedLoads[side]?.invalidate()
        }
        if expanded {
            restore()
        } else if surface(side).overlay != nil {
            update(side) { $0.overlay = nil }
        }
    }

    /// Opens a list on both panels, remembering each panel's overlay so `restore` brings both back.
    func expand(from side: PanelSide) {
        guard !expanded else { return }
        let current = page(side)
        let target = current.showsList ? current : .browser
        savedExpansion = RigWorkspaceExpansion(
            overlays: [.left: overlayPage(.left), .right: overlayPage(.right)],
            left: left.captureNavigation(), right: right.captureNavigation()
        )
        for panel in [PanelSide.left, .right] {
            update(panel) { $0.overlay = target }
        }
    }

    func restore() {
        guard let saved = savedExpansion else { return }
        savedExpansion = nil
        for panel in [PanelSide.left, .right] {
            update(panel) { $0.overlay = saved.overlays[panel].flatMap { $0 } }
        }
        left.restoreNavigation(saved.left)
        right.restoreNavigation(saved.right)
    }

    // MARK: Events

    /// Forget physical state when the bridge stops; pins and page choices still belong to the workspace.
    func resetBridgeControls() {
        clearLoadSubmissions()
        resetAudienceEncoders()
        for side in [PanelSide.left, .right] {
            let current = surface(side)
            guard current.reported || current.pressed else { continue }
            update(side) {
                $0.physical = side.workspaceDecks[0]
                $0.reported = false
                $0.pressed = false
            }
        }
    }

    func setPressed(_ pressed: Bool, on side: PanelSide) {
        guard surface(side).pressed != pressed else { return }
        update(side) { $0.pressed = pressed }
    }

    func handleBrowsePress(down: Bool, on side: PanelSide) {
        let wasPressed = isPressed(side)
        setPressed(down, on: side)
        guard down, !wasPressed else { return }

        let page = page(side)
        let followsDjay = page == .browser && browser(side).source == .linked
        if page.showsList, !linked, !followsDjay {
            requestProtectedLoad(on: side)
        } else if expanded || overlayPage(side) != nil {
            close(side)
        } else if pinnedPage(side) == nil, basePage(side) == .browser {
            place(.deck, on: side)
        }
    }

    /// Stops the linked djay and Next Up reads, for example while the rig is stopped.
    func suspend() {
        setActive(false)
    }

    func resume() {
        setActive(true)
    }
}

extension RigWorkspace {
    /// Receives the model's existing session sample. Observations never write operator page choices.
    func observe(_ readout: RigReadout) {
        let left = page(.left)
        let right = page(.right)
        waveforms.observe(readout)
        observedReadout = readout
        let pagesChanged = page(.left) != left || page(.right) != right
        let revisions = (left: verifiedWaveformRevision(on: .left), right: verifiedWaveformRevision(on: .right))
        // Manifest proof can change independently of the feed sample.
        if pagesChanged || revisions != waveformRevisions {
            waveformRevisions = revisions
            objectWillChange.send()
        }
        if pagesChanged {
            syncBrowsers()
        } else {
            syncNextUp()
        }
    }

    /// The saved document if it validates, else a pre-document saved base layout, else nil.
    private static func storedDocument(in defaults: UserDefaults) -> RigLayoutDocument? {
        if let data = defaults.data(forKey: documentKey), let document = try? RigLayoutDocument.imported(data) {
            return document
        }
        guard let data = defaults.data(forKey: layoutKey),
              let base = try? JSONDecoder().decode(RigPageLayout.self, from: data), base.isValid
        else { return nil }
        return RigLayoutDocument(name: "My layout", layout: base)
    }

    private func setActive(_ isActive: Bool) {
        guard isActive != active else { return }
        if !isActive {
            clearLoadSubmissions()
            resetAudienceEncoders()
        }
        active = isActive
        syncBrowsers()
    }

    /// Points each browser at the page it is actually showing.
    private func syncBrowsers() {
        for side in [PanelSide.left, .right] {
            let browser = browser(side)
            let shown = page(side)
            if shown != .audience {
                resetAudienceEncoders(on: side)
            }
            browser.setPresentation(on: shown, active: active)
            if shown.showsList, shown != .nextUp {
                browser.open()
            }
        }
        syncNextUp(pagesChanged: true)
    }

    private func syncNextUp(pagesChanged: Bool = false) {
        let showing = active && (page(.left) == .nextUp || page(.right) == .nextUp)
        let reference = showing ? observedReadout.flatMap(nextUp.musicReference(in:)) : nil
        let changed = nextUp.update(reference: reference)
        var loaded: Set<String> = []
        if reference != nil, let observedReadout {
            for deck in 1 ... 4 {
                if let track = observedReadout.resolvedLoad(for: deck)?.track {
                    loaded.insert(track)
                }
            }
        }
        guard changed || pagesChanged || loaded != nextUpLoaded else { return }
        nextUpLoaded = loaded
        presentNextUp()
    }

    private func presentNextUp() {
        let presentation = nextUp.presentation(loaded: nextUpLoaded)
        for side in [PanelSide.left, .right] {
            browser(side).presentNextUp(active && page(side) == .nextUp ? presentation : nil)
        }
    }

    private func persistPin(_ side: PanelSide) {
        guard let key = Self.pinKeys[side] else { return }
        if let deck = surface(side).pinnedDeck {
            defaults.set(deck, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    private func surface(_ side: PanelSide) -> Surface {
        surfaces[side] ?? Surface(physical: side.workspaceDecks[0])
    }

    private func update(_ side: PanelSide, _ change: (inout Surface) -> Void) {
        var previous = surface(side)
        var next = previous
        change(&next)
        // Press/release edges are not navigation. Every other surface change invalidates the
        // displayed revision, even if a later event returns to the former deck or page.
        previous.pressed = next.pressed
        if previous != next {
            protectedLoads[side]?.invalidate()
            resetAudienceEncoders(on: side)
        }
        surfaces[side] = next
    }

    private func place(_ page: RigPage, on side: PanelSide) {
        update(side) { surface in
            surface.overlay = nil
            if surface.pinnedPage != nil {
                surface.pinnedPage = page
            } else {
                surface.pages[surface.pinnedDeck ?? surface.physical] = page
            }
        }
    }
}
