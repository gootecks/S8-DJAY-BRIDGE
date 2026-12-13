import CoreGraphics
import Foundation
import S8Views

public enum MainListReading: Equatable {
    /// Music rows of the focused main table. Rows that do not read as a track are left out,
    /// so an index here is an index for `DjayMainList.moveSelection`.
    case snapshot(SidebarSnapshot)
    /// No track table outside the sidebar is in the window.
    case notFound
    /// Tables exist but exactly one of them is not reporting keyboard focus.
    case notFocused
}

/// Reads and moves the selection of djay's main library table (the `Playlist` table at the
/// left of the sidebar), only while that table reports focus. It never presses, loads, opens
/// a context menu or touches Finder; the one write is `AXSelectedRows` on the focused table.
///
/// Evidence (docs/s8/djay-sidebar-access.md, exact-load-validation.md, djay Pro 6.0.2): the
/// table is an `AXTable` in an `AXScrollArea` of the library split group, accepts
/// `AXSelectedRows`, and the sidebar library table has the same role and title. The row
/// layout of the main table and the attribute that marks its focus were not captured; see
/// `isFocused`. Both are checked on every call, so a different layout reads as unavailable
/// rather than as a wrong row.
public final class DjayMainList {
    public static let rowLimit = DjaySidebar.rowLimit

    private static let maxDepth = 6
    private static let containerRoles: Set = ["AXSplitGroup", "AXGroup", "AXScrollArea"]

    private let root: AXRoot

    public init(root: AXRoot) {
        self.root = root
    }

    public func read(limit: Int = DjayMainList.rowLimit) -> MainListReading {
        switch resolve() {
        case .none: return .notFound
        case .some(.notFocused): return .notFocused
        case let .some(.focused(table)):
            let rows = Self.musicRows(table, limit: limit).map(\.row)
            let heading = table.title.isEmpty ? "Main library" : table.title
            return .snapshot(SidebarSnapshot(sidebarOpen: true, tabs: [], heading: heading, rows: rows))
        }
    }

    /// Moves djay's selection by `delta` music rows, clamped to the list. Re-resolves the
    /// focused table first, so a stale reference or lost focus changes nothing.
    @discardableResult
    public func moveSelection(by delta: Int) -> Bool {
        guard delta != 0, case let .some(.focused(table)) = resolve() else { return false }
        let rows = Self.musicRows(table, limit: Self.rowLimit)
        let current = rows.firstIndex { $0.row.selected }
        guard let target = DjaySidebar.targetIndex(count: rows.count, current: current, delta: delta) else {
            return false
        }
        return target == current || table.selectRows([rows[target].node])
    }

    // MARK: Resolution

    private enum Resolved {
        case focused(AXNode)
        case notFocused
    }

    private func resolve() -> Resolved? {
        guard let window = root.window() else { return nil }
        let tables = Self.candidateTables(in: window)
        guard !tables.isEmpty else { return nil }
        let focused = tables.filter(Self.isFocused)
        return focused.count == 1 ? .focused(focused[0]) : .notFocused
    }

    /// Tables outside the sidebar's content area. The sidebar's own tables share role and title.
    static func candidateTables(in window: AXNode) -> [AXNode] {
        let sidebar = SidebarElements.find(in: window)?.scroll.frame
        var found: [AXNode] = []
        func walk(_ node: AXNode, depth: Int) {
            for child in node.children {
                if child.role == "AXTable" {
                    if let sidebar, !sidebar.isEmpty, child.frame.intersects(sidebar) {
                        continue
                    }
                    found.append(child)
                } else if depth < maxDepth, containerRoles.contains(child.role), child.summary != "Decks" {
                    if child.role == "AXScrollArea", let sidebar, child.frame == sidebar {
                        continue
                    }
                    walk(child, depth: depth + 1)
                }
            }
        }
        walk(window, depth: 0)
        return found
    }

    /// Focus is `AXFocused` on the table, or on its selected row. [INFERENCE] The attribute
    /// is the standard AppKit one; it was not observed on djay's main table. If djay never
    /// sets it, the list reads as `.notFocused` and nothing is moved.
    static func isFocused(_ table: AXNode) -> Bool {
        if table.string("AXFocused") == "1" {
            return true
        }
        return table.children.contains { $0.role == "AXRow" && $0.isSelected && $0.string("AXFocused") == "1" }
    }

    // MARK: Rows

    struct MusicRow {
        let node: AXNode
        let row: SidebarSnapshot.Row
    }

    /// A music row has a title and at least one more text (artist, BPM, key or time).
    /// Placeholder rows ("Drop songs here") and headers have a single text and are skipped.
    static func musicRows(_ table: AXNode, limit: Int) -> [MusicRow] {
        var rows: [MusicRow] = []
        var scanned = 0
        for node in table.children where node.role == "AXRow" {
            scanned += 1
            if scanned > limit {
                break
            }
            let fragments = node.descendants(depth: 3)
                .filter { $0.role == "AXStaticText" && !$0.text.isEmpty }
                .map { TextFragment(text: $0.text, frame: $0.frame) }
            guard fragments.count > 1 else { continue }
            let row = RowReader.trackRow(fragments: fragments, bounds: node.frame, selected: node.isSelected)
            if row.title?.isEmpty == false {
                rows.append(MusicRow(node: node, row: row))
            }
        }
        return rows
    }
}
