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
    @State private var moduleID: String?
    @State private var name = ""
    @State private var deckMode: RigDeckMode?
    @State private var footer: RigFooterModule?
    @State private var theme: String?

    private var source: ShowDocument {
        shows.staged ?? shows.active
    }

    var body: some View {
        DisclosureGroup {
            let resolved = source.effective
            let blocked = locked || !shows.unresolvedEquipment.isEmpty
            VStack(alignment: .leading, spacing: 8) {
                Text(shows.staged == nil ? "\(source.name) (live)" : "\(source.name) (staged)")
                    .font(.callout).foregroundStyle(.secondary)
                placements(resolved, blocked: blocked)
                DisclosureGroup("New module") {
                    newModule(resolved)
                        .padding(.top, 6)
                        .disabled(blocked)
                }
                if blocked {
                    Text(locked ? "Use Unlock… at the top of Setup to stage modules."
                        : "Map imported equipment to stage modules.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .padding(.top, 6)
        } label: {
            Label("Workspace modules", systemImage: "rectangle.3.group")
                .font(.headline)
        }
    }

    @ViewBuilder
    private func placements(_ resolved: ShowDocument, blocked: Bool) -> some View {
        if let module = resolved.modules.first(where: { $0.id == moduleID }) ?? resolved.modules.first {
            Picker("Module", selection: Binding(get: { module.id }, set: { moduleID = $0 })) {
                ForEach(resolved.modules) { Text($0.id).tag($0.id) }
            }
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(module.summary)
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                ForEach(ShowPlacement.Side.allCases, id: \.self) { side in
                    Toggle("\(side.rawValue.capitalized) panel", isOn: selection(module.id, side, resolved))
                        .disabled(blocked)
                }
            }
            Text("Toggles stage changes. Later placements override earlier settings; promote to go live.")
                .font(.caption).foregroundStyle(.secondary)
        } else {
            Text("No modules in this show.").font(.callout).foregroundStyle(.secondary)
        }
    }

    private func newModule(_ resolved: ShowDocument) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Module ID", text: $name)
            Text("Use 1–48 letters, digits, dots, underscores or hyphens. Start with a letter or digit.")
                .font(.caption).foregroundStyle(.secondary)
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
                    moduleID = name
                    name = ""
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(!ShowDocument.isSlug(name) || resolved.modules.contains { $0.id == name }
                || (deckMode == nil && footer == nil && theme == nil))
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
