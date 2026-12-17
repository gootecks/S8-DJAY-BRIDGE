import S8Views
import SwiftUI

private enum ShowLocalLayout: EnvironmentKey {
    static let defaultValue = RigLayoutDocument(name: "Standard", layout: .standard)
}

extension EnvironmentValues {
    var showLocalLayout: RigLayoutDocument {
        get { self[ShowLocalLayout.self] }
        set { self[ShowLocalLayout.self] = newValue }
    }
}

@MainActor
struct ShowModuleEditor: View {
    @ObservedObject var shows: RigShows
    let locked: Bool
    let report: (String) -> Void
    @State private var name = ""
    @State private var deckMode: RigDeckMode?
    @State private var footer: RigFooterModule?
    @State private var theme: String?

    private var source: ShowDocument {
        shows.staged ?? shows.active
    }

    var body: some View {
        DisclosureGroup("Workspace modules") {
            let resolved = source.effective
            VStack(alignment: .leading, spacing: 6) {
                Text("Switches stage changes only. Promote to go live. Later placements win for each setting.")
                    .font(.callout).foregroundStyle(.secondary)
                ForEach(resolved.modules) { module in
                    HStack {
                        Text(module.id).fontWeight(.semibold)
                        Text(module.summary).foregroundStyle(.secondary)
                        Spacer()
                        ForEach(ShowPlacement.Side.allCases, id: \.self) { side in
                            Toggle(side.rawValue.capitalized, isOn: selection(module.id, side, resolved))
                        }
                    }
                }
                TextField("New module ID", text: $name)
                Picker("Deck", selection: $deckMode) {
                    Text("Inherit").tag(nil as RigDeckMode?)
                    ForEach(RigDeckMode.allCases, id: \.self) { Text($0.rawValue.capitalized).tag(Optional($0)) }
                }
                Picker("Footer", selection: $footer) {
                    Text("Inherit").tag(nil as RigFooterModule?)
                    ForEach(RigFooterModule.allCases, id: \.self) { Text($0.rawValue.capitalized).tag(Optional($0)) }
                }
                Picker("Show theme", selection: $theme) {
                    Text("Inherit").tag(nil as String?)
                    ForEach(resolved.themes, id: \.name) { Text($0.name).tag(Optional($0.name)) }
                }
                Button("Stage New Module") {
                    var draft = source
                    draft.modules.append(ShowModule(id: name, deckMode: deckMode, footer: footer, theme: theme))
                    if stage(draft) {
                        name = ""
                    }
                }
                .disabled(!ShowDocument.isSlug(name) || resolved.modules.contains { $0.id == name }
                    || (deckMode == nil && footer == nil && theme == nil))
                Text("Use 1–48 letters, digits, dots, underscores or hyphens. Start with a letter or digit.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .disabled(locked || !shows.unresolvedEquipment.isEmpty)
        }
    }

    private func selection(_ id: String, _ side: ShowPlacement.Side, _ resolved: ShowDocument) -> Binding<Bool> {
        Binding(get: {
            resolved.placements.contains { $0.module == id && $0.side == side && $0.enabled }
        }, set: { enabled in
            var draft = source
            draft.setModule(id, on: side, enabled: enabled)
            _ = stage(draft)
        })
    }

    private func stage(_ draft: ShowDocument) -> Bool {
        do {
            try shows.stageComposition(draft, editingPreview: true)
            report("Workspace modules staged. Review the panels before promoting.")
            return true
        } catch {
            report(error.localizedDescription)
            return false
        }
    }
}

private extension ShowModule {
    var summary: String {
        [deckMode?.rawValue, footer.map { "\($0.rawValue) footer" }, theme].compactMap { $0 }.joined(separator: " · ")
    }
}

struct ShowModulePreview: View {
    let show: ShowDocument
    let localLayout: RigLayoutDocument
    @State private var side = PanelSide.left

    var body: some View {
        if !show.modules.isEmpty {
            let document = show.presenting(show.layout ?? localLayout)
            DisclosureGroup("Panel modules · simulated decks") {
                Picker("Panel", selection: $side) {
                    Text("Left").tag(PanelSide.left)
                    Text("Right").tag(PanelSide.right)
                }.pickerStyle(.segmented)
                let enabled = show.placements.filter { $0.enabled && $0.side.rawValue == side.workspaceName }
                Text(enabled.isEmpty ? "No modules enabled" : enabled.map(\.module).joined(separator: " → "))
                if !enabled.isEmpty, document.showSurfaces[side.workspaceName] == nil {
                    Text("The footer overlaps this local layout. Using the original panel.").foregroundStyle(.orange)
                }
                if let input = LayoutPreviewSimulation.playing.input(
                    side: side, page: .deck, layout: document.resolved(for: side)
                ) {
                    LayoutStudioPreviewImage(input: input).equatable()
                }
            }
        }
    }
}
