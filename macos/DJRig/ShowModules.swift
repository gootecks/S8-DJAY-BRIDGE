import S8Views

/// Only presentation choices are portable. Modules cannot change controls, pages or providers.
struct ShowModule: Codable, Equatable, Identifiable {
    var id: String
    var deckMode: RigDeckMode?
    var footer: RigFooterModule?
    var theme: String?
    var requires: RigLayoutRequirements?
}

struct ShowPlacement: Codable, Equatable, Identifiable {
    enum Side: String, Codable, CaseIterable {
        case left, right
    }

    var module: String
    var side: Side
    var enabled: Bool

    var id: String {
        "\(side.rawValue):\(module)"
    }
}

extension RigWorkspace {
    func applyPresentation(_ resolved: ShowDocument, layout: RigLayoutDocument?) {
        let presented = resolved.presenting(layout ?? layoutDocument)
        guard presented != layoutDocument else { return }
        layoutDocument = presented
    }
}

extension RigLayoutDocument {
    /// Show-only changes must not write local defaults or resync the browsers.
    func hasSameBase(as other: RigLayoutDocument) -> Bool {
        var base = other
        base.showSurfaces = showSurfaces
        return base == self
    }
}

extension ShowTheme {
    var panelAccent: String {
        String(accent.dropFirst()).uppercased()
    }

    var panelBackground: String? {
        background.map { String($0.dropFirst()).uppercased() }
    }

    /// Keep the fixed labels readable, not just the selected tab. Legacy visual-only themes
    /// remain portable even when their colors are unsuitable for a panel.
    var readableOnPanel: Bool {
        let base = RigPageLayout.contrastOnBlack(panelBackground ?? "080A0E")
        return RigPageLayout.contrastOnBlack(panelAccent) >= 3 * base
            && RigPageLayout.contrastOnBlack("96A0B0") >= 4.5 * base
    }
}

extension ShowDocument {
    private var exceedsModuleLimits: Bool {
        modules.count > ShowLimits.modules || placements.count > 2 * ShowLimits.modules
    }

    func moduleProblems() -> [String] {
        guard !exceedsModuleLimits else { return ["Too many workspace modules or placements."] }
        var found: [String] = []
        for module in modules {
            if !Self.isSlug(module.id) || module.deckMode == nil && module.footer == nil && module.theme == nil {
                found.append("A module needs a plain ID and at least one of deckMode, footer or theme.")
            }
            if let needs = module.requires, !RigLayoutCapabilities.current.missing(needs).isEmpty {
                found.append("Module '\(module.id)' requires an unsupported capability.")
            }
        }
        if placements.contains(where: { !Self.isSlug($0.module) }) {
            found.append("A placement needs a plain module ID.")
        }
        return found
    }

    func moduleReferences() -> [String] {
        guard !exceedsModuleLimits else { return ["Too many inherited workspace modules or placements."] }
        var found: [String] = []
        for module in modules {
            guard let name = module.theme else { continue }
            guard let theme = themes.first(where: { $0.name == name }) else {
                found.append("Module '\(module.id)' names an unknown theme.")
                continue
            }
            if !theme.readableOnPanel {
                found.append("Theme '\(name)' needs a brighter accent or darker background for the panels.")
            }
        }
        for placement in placements where !modules.contains(where: { $0.id == placement.module }) {
            found.append("Unknown module '\(placement.module)' on \(placement.side.rawValue).")
        }
        if let layout {
            for (side, panel) in showSurfaces(over: layout) {
                found += panel.problems.map { "Modules on \(side): \($0)" }
            }
        }
        return found
    }

    /// A local placement overrides an inherited switch without editing the shared definition.
    mutating func setModule(_ id: String, on side: ShowPlacement.Side, enabled: Bool) {
        let switchValue = ShowPlacement(module: id, side: side, enabled: enabled)
        if let index = placements.firstIndex(where: { $0.id == switchValue.id }) {
            placements[index] = switchValue
        } else {
            placements.append(switchValue)
        }
    }

    /// Called on the effective show. Fold only the fields each enabled module supplies, in order.
    private func showSurfaces(over document: RigLayoutDocument) -> [String: RigPageLayout] {
        var result: [String: RigPageLayout] = [:]
        for placement in placements where placement.enabled {
            guard let module = modules.first(where: { $0.id == placement.module }) else { continue }
            let key = placement.side.rawValue
            var panel = result[key] ?? document.surfaces[key] ?? document.layout
            if let mode = module.deckMode {
                panel.deckMode = mode
            }
            if let footer = module.footer {
                panel.footerModule = footer
            }
            if let name = module.theme, let theme = themes.first(where: { $0.name == name }) {
                panel.accent = theme.panelAccent
                panel.showBackground = theme.panelBackground
            }
            result[key] = panel
        }
        return result
    }

    /// The local layout may have changed since promotion. Never expose an overlapping footer.
    func presenting(_ document: RigLayoutDocument) -> RigLayoutDocument {
        var result = document
        result.showSurfaces = showSurfaces(over: document).filter(\.value.isValid)
        return result
    }
}
