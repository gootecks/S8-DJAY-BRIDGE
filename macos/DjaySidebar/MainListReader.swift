import Foundation
import S8Views

public enum MainListReading: Equatable {
    case snapshot(SidebarSnapshot)
    /// No verified main track table in the window.
    case notFound
    /// No unambiguous main track table has focus.
    case notFocused
}

/// Reads djay's main library. Its table is a document view whose frame can extend underneath
/// the sidebar; the enclosing scroll area and the library split are the stable boundaries.
/// The only write is AXSelectedRows, relative to one verified selected track.
public final class DjayMainList {
    public static let rowLimit = DjaySidebar.rowLimit

    private static let maxDepth = 6
    private static let containerRoles: Set = ["AXSplitGroup", "AXGroup"]
    private static let focusChildRoles: Set = ["AXRow", "AXCell", "AXStaticText"]

    private let root: AXRoot
    private var lastRead: SelectionReference?

    /// Identity of the last observed table and ordered row handles, not of the songs.
    /// Selection-only changes do not create a new revision.
    public var revision: UUID? {
        lastRead?.revision
    }

    private struct SelectionReference {
        let revision: UUID
        let table: TrackTable
        let title: String
        let limit: Int
        let nodes: [AXNode]
        let tracks: [TableRow]

        func matches(_ candidate: TrackTable, title: String, limit: Int, nodes: [AXNode]) -> Bool {
            self.limit == limit && self.title == title && table.matches(candidate) && hasSameRows(nodes)
        }

        func hasSameRows(_ other: [AXNode]) -> Bool {
            nodes.count == other.count && zip(nodes, other).allSatisfy { $0.isSameNode(as: $1) }
        }
    }

    public init(root: AXRoot) {
        self.root = root
    }

    public func read(limit: Int = DjayMainList.rowLimit) -> MainListReading {
        let previous = lastRead
        lastRead = nil
        switch resolve() {
        case .none: return .notFound
        case .some(.notFocused): return .notFocused
        case let .some(.focused(table)):
            let nodes = table.node.nodes("AXRows", limit: limit) ?? []
            let tracks = table.musicRows(in: nodes, selected: table.selectedRow())
            let title = table.node.title
            let revision = if let previous, previous.matches(table, title: title, limit: limit, nodes: nodes) {
                previous.revision
            } else {
                UUID()
            }
            lastRead = SelectionReference(
                revision: revision, table: table, title: title, limit: limit, nodes: nodes, tracks: tracks
            )
            let heading = title.isEmpty ? "Main library" : title
            return .snapshot(SidebarSnapshot(tabs: [], heading: heading, rows: tracks.map(\.row)))
        }
    }

    /// Display only. Reuse the last read's positions only while the focused table,
    /// ordered row handles (including placeholders) and selected track still agree.
    public func readSelection() -> Int? {
        guard let reference = lastRead,
              let node = focusedTable(), node.isSameNode(as: reference.table.node),
              node.title == reference.title,
              let nodes = node.nodes("AXRows", limit: reference.limit), reference.hasSameRows(nodes),
              let selected = reference.table.selectedRow(),
              let index = reference.tracks.firstIndex(where: { $0.node.isSameNode(as: selected) }) else { return nil }
        let previous = reference.tracks[index].row
        guard reference.table.track(selected, selected: previous.selected) == previous,
              focusedTable()?.isSameNode(as: node) == true,
              reference.table.selectedRow()?.isSameNode(as: selected) == true else { return nil }
        return index
    }

    /// Best-effort title for refusal messages, not evidence for selecting or loading.
    public func selectedTitle() -> String? {
        guard case let .some(.focused(table)) = resolve(), let selected = table.selectedRow() else { return nil }
        return table.track(selected, selected: true)?.title
    }

    /// Move only from the last full reading, never by adopting a replacement table,
    /// selection or destination that happens to be under focus when the turn arrives.
    @discardableResult
    public func moveSelection(by delta: Int) -> Bool {
        guard delta != 0, let reference = lastRead,
              let current = reference.tracks.firstIndex(where: \.row.selected) else { return false }
        let count = reference.tracks.count
        let step = min(max(delta, -count), count)
        guard let target = DjaySidebar.targetIndex(count: count, current: current, delta: step),
              case let .some(.focused(table)) = resolve(), reference.table.matches(table) else { return false }

        let selected = reference.tracks[current]
        let destination = reference.tracks[target]
        guard table.track(selected.node, selected: true) == selected.row,
              target == current || table.track(destination.node, selected: false) == destination.row,
              table.node.title == reference.title,
              let nodes = table.node.nodes("AXRows", limit: reference.limit), reference.hasSameRows(nodes),
              table.selectedRow()?.isSameNode(as: selected.node) == true,
              focusedTable()?.isSameNode(as: table.node) == true else { return false }
        return target == current || table.node.selectRows([destination.node])
    }

    // MARK: Resolution

    private enum Resolved {
        case focused(TrackTable)
        case notFocused
    }

    private func resolve() -> Resolved? {
        guard let window = root.window() else { return nil }
        let tables = Self.candidateTables(in: window)
        guard let table = tables.first else { return nil }
        guard tables.count == 1, focusedTable()?.isSameNode(as: table.node) == true else { return .notFocused }
        return .focused(table)
    }

    private func focusedTable() -> AXNode? {
        // The application can keep a focused element even when another app is frontmost.
        // AXFocused on the table itself is not authoritative in that case.
        var node = root.focusedElement()
        for _ in 0 ..< 4 {
            guard let current = node else { return nil }
            let role = current.role
            if role == "AXTable" {
                return current
            }
            guard Self.focusChildRoles.contains(role) else { return nil }
            node = current.node("AXParent")
        }
        return nil
    }

    private static func candidateTables(in window: AXNode) -> [TrackTable] {
        let sidebar = SidebarElements.find(in: window)?.scroll
        var found: [TrackTable] = []
        func walk(_ node: AXNode, depth: Int) {
            let children = node.children
            if node.role == "AXSplitGroup" {
                found.append(contentsOf: tracksInSplit(children, excluding: sidebar))
            }
            guard depth < maxDepth else { return }
            for child in children where containerRoles.contains(child.role) {
                walk(child, depth: depth + 1)
            }
        }
        walk(window, depth: 0)
        return found
    }

    private static func tracksInSplit(_ children: [AXNode], excluding sidebar: AXNode?) -> [TrackTable] {
        let panes = children.filter { $0.role == "AXScrollArea" && sidebar?.isSameNode(as: $0) != true }
        guard panes.count > 1 else { return [] }
        let contents = panes.map(\.children)
        let navigation = contents.map { $0.contains { $0.role == "AXOutline" } }
        guard navigation.contains(true) else { return [] }
        return contents.indices.filter { !navigation[$0] }.flatMap { index in
            contents[index].compactMap(TrackTable.init)
        }
    }
}

private struct TrackTable {
    enum Column: String {
        case locationType
        case name
        case artist
        case duration
        case bpm
        case key
    }

    let node: AXNode
    let columns: [Int: Column]

    init?(_ node: AXNode) {
        guard node.role == "AXTable", let attributes = node.nodes("AXColumns", limit: nil) else { return nil }
        var columns: [Int: Column] = [:]
        for attribute in attributes {
            guard let field = Column(rawValue: attribute.string("AXIdentifier")),
                  let index = Int(attribute.string("AXIndex")) else { continue }
            columns[index] = field
        }
        guard columns.values.contains(.name), columns.count > 1 else { return nil }
        self.node = node
        self.columns = columns
    }

    func matches(_ other: Self) -> Bool {
        node.isSameNode(as: other.node) && columns == other.columns
    }

    func selectedRow() -> AXNode? {
        guard let rows = node.nodes("AXSelectedRows", limit: 2), rows.count == 1 else { return nil }
        return rows[0]
    }

    func musicRows(in rows: [AXNode], selected: AXNode?) -> [TableRow] {
        rows.compactMap { row in
            track(row, selected: selected?.isSameNode(as: row) == true)
                .map { TableRow(node: row, row: $0) }
        }
    }

    func track(_ row: AXNode, selected: Bool) -> SidebarSnapshot.Row? {
        var text: [Column: String] = [:]
        var hasOrigin = false
        for cell in row.children {
            guard let index = cell.columnIndex, let column = columns[index] else { continue }
            if column == .locationType {
                hasOrigin = cell.children.contains { $0.role == "AXImage" && $0.summary.hasPrefix("icon origin ") }
            } else if let value = cell.children.first(where: { $0.role == "AXStaticText" })?.text, !value.isEmpty {
                text[column] = value
            }
        }
        // Placeholder rows can have a name cell, but no track origin or track metadata.
        guard let name = text[.name], hasOrigin || text.count > 1 else { return nil }
        return SidebarSnapshot.Row(
            kind: .track, title: name, artist: text[.artist], bpm: text[.bpm],
            key: text[.key], time: text[.duration], selected: selected
        )
    }
}
