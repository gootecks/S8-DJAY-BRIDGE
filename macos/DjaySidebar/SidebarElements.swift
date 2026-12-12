import CoreGraphics
import Foundation

struct SidebarTab {
    let id: String
    let label: String
    let node: AXNode
    let frame: CGRect
}

struct SidebarElements {
    let tabs: [SidebarTab]
    let scroll: AXNode
    let content: [AXNode]
    let sidebarChrome: [AXNode]
    /// djay 6's Library source picker is a sibling of the split pane that wraps the scroll area.
    let libraryPane: [AXNode]?

    var table: AXNode? {
        content.first { $0.role == "AXTable" }
    }

    private static let maxDepth = 4
    private static let containerRoles = ["AXSplitGroup", "AXGroup"]
    private static let tabIDs = ["library", "queue", "match", "session", "info"]

    private struct Child {
        let node: AXNode
        let role: String
        let frame: CGRect
    }

    static func find(in node: AXNode, depth: Int = 0) -> SidebarElements? {
        let children = node.children
        let buttons = children.compactMap { child -> SidebarTab? in
            guard child.role == "AXButton" else { return nil }
            let id = child.summary.lowercased()
            guard tabIDs.contains(id) else { return nil }
            let help = child.string("AXHelp")
            return SidebarTab(id: id, label: help.isEmpty ? id.capitalized : help, node: child, frame: child.frame)
        }
        let strips = Dictionary(grouping: buttons) { Int($0.frame.minY) }
        if let strip = strips.values.first(where: { Set($0.map(\.id)).count == tabIDs.count }) {
            let ordered = strip.sorted { $0.frame.minX < $1.frame.minX }
            let left = ordered[0].frame.minX
            let top = ordered[0].frame.minY
            let right = ordered[ordered.count - 1].frame.maxX
            let pane = children.compactMap { child -> Child? in
                let frame = child.frame
                guard frame.minY > top, frame.minX >= left - 8, frame.minX < right else { return nil }
                return Child(node: child, role: child.role, frame: frame)
            }
            if let found = sidebar(tabs: ordered, in: pane, midpoint: (left + right) / 2) {
                return found
            }
        }
        guard depth < maxDepth else { return nil }
        for child in children where containerRoles.contains(child.role) {
            if let found = find(in: child, depth: depth + 1) {
                return found
            }
        }
        return nil
    }

    private static func sidebar(tabs: [SidebarTab], in pane: [Child], midpoint: CGFloat) -> SidebarElements? {
        let chrome = pane.filter { $0.role == "AXStaticText" || $0.role == "AXPopUpButton" }.map(\.node)
        if let scroll = pane.first(where: { $0.role == "AXScrollArea" && $0.frame.maxX > midpoint })?.node {
            return SidebarElements(tabs: tabs, scroll: scroll, content: scroll.children,
                                   sidebarChrome: chrome, libraryPane: nil)
        }
        guard chrome.contains(where: { $0.role == "AXPopUpButton" && $0.summary == "Source" }) else { return nil }
        var fallback: SidebarElements?
        for child in pane where child.role == "AXSplitGroup" && child.frame.maxX > midpoint {
            let wrapped = child.node.children
            for scroll in wrapped where scroll.role == "AXScrollArea" {
                let candidate = SidebarElements(tabs: tabs, scroll: scroll, content: scroll.children,
                                                sidebarChrome: chrome, libraryPane: wrapped)
                // Expanded sources can put a playlists outline above the track table.
                if candidate.table != nil {
                    return candidate
                }
                fallback = fallback ?? candidate
            }
        }
        return fallback
    }
}
