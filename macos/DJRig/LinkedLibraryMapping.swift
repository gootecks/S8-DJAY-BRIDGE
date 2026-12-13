import Foundation
import S8Views

extension LinkedSnapshot {
    /// Keeps the rows `DjaySidebar.moveSelection` can land on (tracks and actions), so an
    /// index here is an index there. Headers are dropped.
    init(sidebar: SidebarSnapshot) {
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
        let tabLabel = sidebar.tabs.first(where: \.selected)?.label
        self.init(
            source: sidebar.heading ?? tabLabel ?? LinkedTarget.sidebar.name,
            rows: rows,
            selected: selectable.firstIndex(where: \.selected)
        )
    }
}
