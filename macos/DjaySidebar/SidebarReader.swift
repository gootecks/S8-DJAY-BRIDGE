import CoreGraphics
import Foundation
import S8Views

enum SidebarReader {
    static let aliases = ["playlist": "library", "history": "session"]
    static let headingBand: CGFloat = 30

    private static func contentTitle(_ elements: SidebarElements) -> String {
        let title = elements.scroll.title
        if !title.isEmpty {
            return title
        }
        if let heading = headingText(in: elements.content) ?? headingText(in: elements.sidebarChrome) {
            return heading
        }
        return elements.table?.title ?? ""
    }

    private static func headingText(in nodes: [AXNode]) -> String? {
        for node in nodes where node.role == "AXStaticText" {
            let text = node.text
            if !text.isEmpty {
                return text
            }
        }
        return nil
    }

    static func selectedTabID(_ elements: SidebarElements) -> String? {
        if elements.libraryPane != nil {
            return "library"
        }
        let title = contentTitle(elements).lowercased()
        if let direct = elements.tabs.first(where: { $0.id == title || $0.label.lowercased() == title }) {
            return direct.id
        }
        return aliases[title].flatMap { alias in elements.tabs.first { $0.id == alias }?.id }
    }

    static func subtabButtons(_ elements: SidebarElements) -> [AXNode] {
        elements.content.filter { $0.role == "AXButton" && ["Info", "Related"].contains($0.title) }
            .sorted { $0.frame.minX < $1.frame.minX }
    }

    static func subtabs(_ elements: SidebarElements) -> [SidebarSnapshot.Tab] {
        let buttons = subtabButtons(elements)
        guard buttons.count >= 2 else { return [] }
        let selected = elements.content.contains { $0.role == "AXOutline" } ? "Info" : "Related"
        return buttons.map { button in
            let title = button.title
            return SidebarSnapshot.Tab(id: title.lowercased(), label: title, selected: title == selected)
        }
    }

    static func snapshot(_ elements: SidebarElements, limit: Int, capturedAt: String? = nil) -> SidebarSnapshot {
        let current = selectedTabID(elements)
        let (heading, rows) = readRows(elements, tab: current, limit: limit)
        let subs = subtabs(elements)
        let shown = subs.first(where: \.selected)?.label ?? heading
        return SidebarSnapshot(
            capturedAt: capturedAt,
            tabs: elements.tabs.map { SidebarSnapshot.Tab(id: $0.id, label: $0.label, selected: $0.id == current) },
            subtabs: subs,
            heading: shown.isEmpty ? nil : shown,
            rows: rows
        )
    }

    static func closedSnapshot(capturedAt: String? = nil) -> SidebarSnapshot {
        SidebarSnapshot(capturedAt: capturedAt, sidebarOpen: false, tabs: [], rows: [])
    }

    private static func readRows(
        _ elements: SidebarElements, tab: String?, limit: Int
    ) -> (String, [SidebarSnapshot.Row]) {
        if let library = elements.libraryPane {
            let source = elements.sidebarChrome.first { $0.role == "AXPopUpButton" && $0.summary == "Source" }
            let heading = headingText(in: library) ?? source?.title ?? ""
            return (heading, trackRows(elements.table, limit: limit))
        }

        let scrollTop = elements.scroll.frame.minY
        let cutoff = scrollTop + headingBand
        let statics = elements.content.compactMap { node -> TextFragment? in
            guard node.role == "AXStaticText" else { return nil }
            let text = node.text
            return text.isEmpty ? nil : TextFragment(text: text, frame: node.frame)
        }
        let heading = statics.first { $0.frame.minY < cutoff }?.text
            ?? elements.content.first { $0.role == "AXButton" && $0.summary == "Source" }?.title
            ?? contentTitle(elements)

        var below = statics.filter { $0.frame.minY >= cutoff }
        var rows: [SidebarSnapshot.Row] = []
        let table = elements.table
        if tab == "info" {
            let outline = elements.content.first { $0.role == "AXOutline" }
            let fields = outline.map(RowReader.infoFields) ?? []
            if !below.isEmpty {
                rows.append(withInfoFields(RowReader.summaryRow(fragments: below), fields: fields))
            }
            rows += fields.map { SidebarSnapshot.Row(kind: .header, text: "\($0.name): \($0.value)") }
        } else {
            // Match exposes its seed track and its hidden drop hint alongside the results.
            // Only the result count (just above the table) belongs with populated results.
            if tab == "match", let table, elements.content.contains(where: {
                $0.role == "AXButton" && $0.string("AXHelp") == "Refresh"
            }) {
                let resultHeader = table.frame.minY - headingBand
                below = below.filter { $0.frame.minY >= resultHeader }
            }
            rows += below.sorted { $0.frame.minY < $1.frame.minY }
                .map { SidebarSnapshot.Row(kind: .header, text: $0.text) }
        }
        rows += trackRows(table, limit: limit)
        for sibling in elements.sidebarChrome where sibling.role == "AXStaticText" && sibling.frame.minY >= scrollTop {
            let text = sibling.text
            if !text.isEmpty {
                rows.append(SidebarSnapshot.Row(kind: .header, text: text))
            }
        }
        return (heading, rows)
    }

    private static func trackRows(_ table: AXNode?, limit: Int) -> [SidebarSnapshot.Row] {
        guard let table else { return [] }
        return RowReader.tableRows(table, limit: limit).map(\.row)
    }

    private static func withInfoFields(
        _ summary: SidebarSnapshot.Row, fields: [(name: String, value: String)]
    ) -> SidebarSnapshot.Row {
        let artist = fields.first { $0.name == "ARTIST" }?.value ?? summary.artist
        var title = summary.title
        if title?.isEmpty ?? true {
            title = fields.first { $0.name == "TITLE" }?.value ?? ""
        }
        return SidebarSnapshot.Row(
            kind: .track, title: title, artist: artist, bpm: summary.bpm, key: summary.key,
            time: summary.time, selected: true
        )
    }
}
