import S8Views

extension RigWorkspace {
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

    /// The base layout. Setting it replaces the whole document, dropping overrides and page rules.
    var pageLayout: RigPageLayout {
        get { layoutDocument.layout }
        set { layoutDocument = RigLayoutDocument(name: layoutDocument.name, layout: newValue) }
    }

    func deck(_ side: PanelSide) -> Int {
        let surface = surfaces[side]
        return surface?.pinnedDeck ?? surface?.physical ?? side.workspaceDecks[0]
    }

    func pinnedDeck(_ side: PanelSide) -> Int? {
        surfaces[side]?.pinnedDeck
    }

    func pinnedPage(_ side: PanelSide) -> RigPage? {
        surfaces[side]?.pinnedPage
    }

    /// Whether the panel is following a selector the bridge has reported, rather than pinned or unreported.
    func isFollowing(_ side: PanelSide) -> Bool {
        guard let surface = surfaces[side] else { return false }
        return surface.pinnedDeck == nil && surface.reported
    }

    func overlayPage(_ side: PanelSide) -> RigPage? {
        surfaces[side]?.overlay
    }

    func isPressed(_ side: PanelSide) -> Bool {
        surfaces[side]?.pressed ?? false
    }

    func page(_ side: PanelSide) -> RigPage {
        overlayPage(side) ?? basePage(side)
    }

    /// The page shown with no overlay: what closing the overlay returns to.
    func basePage(_ side: PanelSide) -> RigPage {
        let surface = surfaces[side]
        let deck = surface?.pinnedDeck ?? surface?.physical ?? side.workspaceDecks[0]
        if let explicit = surface?.pinnedPage ?? surface?.pages[deck] {
            return explicit
        }
        guard let rule = layoutDocument.pageRules[side.workspaceName],
              let playing = observedReadout?.freshLoadedReading(for: deck)?.observedPlaying
        else { return Self.defaultPage }
        return playing ? rule.playing : rule.idle
    }

    func isAutomatic(_ side: PanelSide) -> Bool {
        guard let surface = surfaces[side] else { return true }
        return surface.pinnedPage == nil && surface.pages[surface.pinnedDeck ?? surface.physical] == nil
    }
}
