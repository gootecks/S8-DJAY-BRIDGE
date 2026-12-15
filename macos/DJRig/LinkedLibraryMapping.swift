import Foundation
import S8Views

extension LinkedSnapshot {
    /// Keeps the rows `DjaySidebar.moveSelection` can land on (tracks and actions), so an
    /// index here is an index there. Headers are dropped.
    init(sidebar: SidebarSnapshot, target: LinkedTarget = .sidebar) {
        let selectable = sidebar.rows.filter(\.isSelectable)
        let rows = selectable.map { row -> LinkedRow in
            switch row.kind {
            case .track:
                let detail = [row.artist, row.bpm, row.key, row.time].compactMap { $0 }.filter { !$0.isEmpty }
                return LinkedRow(title: row.title ?? row.text ?? "", subtitle: detail.joined(separator: " · "))
            default:
                return LinkedRow(title: row.text ?? row.title ?? "", subtitle: "")
            }
        }
        let tab = sidebar.tabs.first(where: \.selected)
        let subtab = sidebar.subtabs.first(where: \.selected)
        let systemLabel = switch tab?.id {
        case "queue": LinkedTarget.queue.name
        case "match": LinkedTarget.match.name
        default: sidebar.heading ?? tab?.label ?? target.name
        }
        let source = target == .mainList ? "Main list · \(systemLabel)" : systemLabel
        self.init(
            source: source, rows: rows, selected: selectable.firstIndex(where: \.selected),
            context: [tab?.id, subtab?.id].compactMap { $0 }
        )
    }
}
