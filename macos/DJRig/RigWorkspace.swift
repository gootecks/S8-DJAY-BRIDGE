import Combine
import Foundation
import S8Views

extension PanelSide {
    /// The two decks the physical A/C (left) and B/D (right) selector chooses between.
    var workspaceDecks: [Int] {
        self == .left ? [1, 3] : [2, 4]
    }

    var workspaceOpposite: PanelSide {
        self == .left ? .right : .left
    }

    var workspaceName: String {
        self == .left ? "left" : "right"
    }
}

extension RigPage {
    /// Pages backed by a `RigBrowser` list.
    var showsList: Bool {
        switch self {
        case .browser, .upNext, .requests, .parkingLot, .nextUp: true
        case .coach, .deck: false
        }
    }
}

/// Per-panel page, deck and overlay state, kept separate for the left (A/C) and right (B/D) panels.
///
/// The displayed deck follows the physical selector unless pinned. The displayed page is, in order:
/// the temporary overlay, the pinned page, the page remembered for the displayed deck, then Coach.
/// Nothing here loads a track or sends a hardware command.
@MainActor
final class RigWorkspace: ObservableObject {
    struct Surface: Equatable {
        var physical: Int
        var pinnedDeck: Int?
        var pinnedPage: RigPage?
        var overlay: RigPage?
        var pages: [Int: RigPage] = [:]
        var pressed = false
        /// True once the current bridge has reported this selector.
        var reported = false
    }

    static let browseRouteKey = "DJRig.browseRoute"
    /// Legacy key holding a bare base layout; read once as a fallback for `documentKey`.
    static let layoutKey = "DJRig.pageLayout"
    static let documentKey = "DJRig.layoutDocument"
    static let pinKeys: [PanelSide: String] = [.left: "DJRig.workspace.leftPin", .right: "DJRig.workspace.rightPin"]
    /// The page every deck shows until the user explicitly picks another.
    static let defaultPage = RigPage.deck

    let left: RigBrowser
    let right: RigBrowser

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
            guard layoutDocument != oldValue, let data = try? layoutDocument.exported() else { return }
            defaults.set(data, forKey: Self.documentKey)
        }
    }

    /// The base layout. Setting it replaces the whole document, dropping any side overrides.
    var pageLayout: RigPageLayout {
        get { layoutDocument.layout }
        set { layoutDocument = RigLayoutDocument(name: layoutDocument.name, layout: newValue) }
    }

    @Published var browseRoute: RigBrowseRoute = .none {
        didSet {
            guard browseRoute != oldValue else { return }
            defaults.set(browseRoute.rawValue, forKey: Self.browseRouteKey)
            for side in [PanelSide.left, .right] where oldValue.owns(side) {
                setPressed(false, on: side)
            }
        }
    }

    private let defaults: UserDefaults
    private var active = true
    private var savedOverlays: [PanelSide: RigPage?]?
    private var forwarding: [AnyCancellable] = []

    init(defaults: UserDefaults = .standard, left: RigBrowser? = nil, right: RigBrowser? = nil) {
        self.defaults = defaults
        self.left = left ?? RigBrowser()
        self.right = right ?? RigBrowser()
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
        forwarding = [self.left, self.right].map { browser in
            browser.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        }
    }

    // MARK: Reading

    var expanded: Bool {
        savedOverlays != nil
    }

    func browser(_ side: PanelSide) -> RigBrowser {
        side == .left ? left : right
    }

    func deck(_ side: PanelSide) -> Int {
        let surface = surface(side)
        return surface.pinnedDeck ?? surface.physical
    }

    func pinnedDeck(_ side: PanelSide) -> Int? {
        surface(side).pinnedDeck
    }

    func pinnedPage(_ side: PanelSide) -> RigPage? {
        surface(side).pinnedPage
    }

    /// Whether the panel is following a selector the bridge has reported, rather than pinned or unreported.
    func isFollowing(_ side: PanelSide) -> Bool {
        let surface = surface(side)
        return surface.pinnedDeck == nil && surface.reported
    }

    func overlayPage(_ side: PanelSide) -> RigPage? {
        surface(side).overlay
    }

    func isPressed(_ side: PanelSide) -> Bool {
        surface(side).pressed
    }

    func page(_ side: PanelSide) -> RigPage {
        surface(side).overlay ?? basePage(side)
    }

    /// The page shown with no overlay: what closing the overlay returns to.
    func basePage(_ side: PanelSide) -> RigPage {
        let surface = surface(side)
        return surface.pinnedPage ?? surface.pages[surface.pinnedDeck ?? surface.physical] ?? Self.defaultPage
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

    /// Explicit page choice: dismisses an overlay, and ends an expansion by restoring both contexts first.
    func show(_ page: RigPage, on side: PanelSide) {
        restore()
        place(page, on: side)
        openBrowser(for: page, on: side)
        if linked {
            place(page, on: side.workspaceOpposite)
            openBrowser(for: page, on: side.workspaceOpposite)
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
        self.linked = linked
    }

    // MARK: Overlay

    /// Temporary page above the base page. A pinned page refuses automatic overlays.
    @discardableResult
    func overlay(_ page: RigPage, on side: PanelSide, automatic: Bool = false) -> Bool {
        if automatic, surface(side).pinnedPage != nil {
            return false
        }
        update(side) { $0.overlay = page }
        openBrowser(for: page, on: side)
        return true
    }

    /// Dismisses the overlay on `side`; during an expansion restores both panels.
    func close(_ side: PanelSide) {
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
        savedOverlays = [.left: surface(.left).overlay, .right: surface(.right).overlay]
        for panel in [PanelSide.left, .right] {
            update(panel) { $0.overlay = target }
            openBrowser(for: target, on: panel)
        }
    }

    func restore() {
        guard let saved = savedOverlays else { return }
        savedOverlays = nil
        for panel in [PanelSide.left, .right] {
            update(panel) { $0.overlay = saved[panel] ?? nil }
        }
    }

    // MARK: Events

    /// Forget physical state when the bridge stops; pins and page choices still belong to the workspace.
    func resetBridgeControls() {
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

    /// A Browse press dismisses one layer without changing pins or mirroring a page choice.
    func handleBrowsePress(down: Bool, on side: PanelSide) {
        let wasPressed = isPressed(side)
        setPressed(down, on: side)
        guard down, !wasPressed else { return }

        if expanded || overlayPage(side) != nil {
            close(side)
        } else if pinnedPage(side) == nil, basePage(side) == .browser {
            place(.deck, on: side)
        }
    }

    /// Stops the linked djay reads on both panels, for example while the rig is stopped.
    func suspend() {
        setActive(false)
    }

    func resume() {
        setActive(true)
    }
}

extension RigWorkspace {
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
        active = isActive
        syncBrowsers()
    }

    /// Points each browser at the list page shown on its side, and polls djay only while that list is visible.
    private func syncBrowsers() {
        for side in [PanelSide.left, .right] {
            let browser = browser(side)
            let shown = page(side)
            if browser.focusPage != shown {
                browser.focusPage = shown
            }
            guard browser.source == .linked else { continue }
            // Linked djay reads run only on the Browser page, never on other lists or Deck, and not while suspended.
            if shown == .browser, active {
                browser.linked?.open()
            } else {
                browser.linked?.close()
            }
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
        var surface = surface(side)
        change(&surface)
        surfaces[side] = surface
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

    private func openBrowser(for page: RigPage, on side: PanelSide) {
        if page.showsList {
            browser(side).open()
        }
    }
}
