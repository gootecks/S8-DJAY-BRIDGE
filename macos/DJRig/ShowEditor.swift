import S8Views
import SwiftUI

/// Edits the composition (controls and macros) of the staged-or-active show as a draft.
/// Nothing changes until the user confirms staging; staging never touches the live show.
@MainActor
struct ShowEditor: View {
    @ObservedObject var shows: RigShows
    @ObservedObject var workspace: RigWorkspace
    let locked: Bool
    let report: (String) -> Void

    @State private var bindings: [RigBinding] = []
    @State private var macros: [RigMacro] = []
    @State private var base: RigShows.DraftBase?
    @State private var confirming = false
    @State private var confirmingLayout = false
    @State private var reviewedBase: RigShows.DraftBase?
    @State private var reviewedLayout: RigLayoutDocument?
    @State private var selection = EditorSection.controls
    @State private var bindingID: String?
    @State private var macroID: String?

    private enum EditorSection: CaseIterable, Hashable {
        case controls, macros, layout
    }

    private var source: ShowDocument {
        (base ?? shows.draftBase).document
    }

    private var changed: Bool {
        base != nil && (bindings != source.bindings || macros != source.macros)
    }

    private var stale: Bool {
        base.map { $0 != shows.draftBase } ?? false
    }

    private var layoutDiffers: Bool {
        source.layout != workspace.layoutDocument
    }

    private var layoutConfirmationTitle: LocalizedStringKey {
        changed ? "Stage the layout and draft edits?" : "Stage the current layout?"
    }

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 8) {
                Text(base?.staged == nil ? "Draft from \(source.name) (live)" : "Draft from \(source.name) (staged)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if stale {
                    ShowDraftConflict(reload: load)
                }
                Picker("Edit", selection: $selection) {
                    ForEach(EditorSection.allCases, id: \.self) { section in
                        Text(title(for: section)).tag(section)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                editor
                if selection != .layout {
                    HStack {
                        Button("Reset Draft", action: load).disabled(stale || !changed)
                        Button("Stage Changes…") {
                            reviewedBase = base
                            confirming = true
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(locked || stale || !changed)
                    }
                }
                if locked {
                    Text("Use Unlock… at the top of Setup to stage edits.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .padding(.top, 6)
        } label: {
            Label("Edit controls, macros and layout", systemImage: "slider.horizontal.3")
                .font(.headline)
        }
        .preference(key: RigDraftKey.self, value: changed ? "show edits" : "")
        .onAppear {
            if base == nil {
                load()
            }
        }
        .onChange(of: shows.draftBase) { _ in
            confirming = false
            confirmingLayout = false
            if !changed {
                load()
            }
        }
        .alert(layoutConfirmationTitle, isPresented: $confirmingLayout) {
            Button("Stage") { stageLayout() }
            Button("Cancel", role: .cancel) {}
        } message: {
            if changed {
                Text("This stages your workspace layout and any unstaged edits to controls or macros together. "
                    + "The live show changes only when you promote.")
            } else {
                Text("This stages your workspace layout without changing controls or macros. "
                    + "The live show changes only when you promote.")
            }
        }
        .alert("Stage these edits?", isPresented: $confirming) {
            Button("Stage") { stage() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The edits become a preview with conflicts checked. "
                + "The live show is unchanged until you promote.")
        }
    }

    private func title(for section: EditorSection) -> String {
        switch section {
        case .controls: "Controls (\(bindings.count))"
        case .macros: "Macros (\(macros.count))"
        case .layout: "Layout"
        }
    }

    @ViewBuilder
    private var editor: some View {
        switch selection {
        case .controls: controls
        case .macros: macroEditor
        case .layout:
            Text("Workspace layout: \(workspace.layoutDocument.name)")
                .font(.callout)
            Button(changed ? "Stage Layout and Draft Edits…" : "Stage Current Layout…") {
                reviewedBase = base
                reviewedLayout = workspace.layoutDocument
                confirmingLayout = true
            }
            .buttonStyle(.borderedProminent)
            .disabled(locked || stale || !layoutDiffers)
        }
    }

    @ViewBuilder
    private var controls: some View {
        if let binding = bindings.first(where: { $0.id == bindingID }) ?? bindings.first {
            Picker("Control", selection: Binding(get: { binding.id }, set: { bindingID = $0 })) {
                ForEach(bindings) {
                    Text(describe($0)).tag($0.id)
                }
            }
            HStack {
                Text(describe(binding)).font(.callout.monospaced())
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Remove Control", role: .destructive) { bindings.removeAll { $0.id == binding.id } }
                    .disabled(locked || stale)
            }
        } else {
            Text("No controls in this draft.").font(.callout).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var macroEditor: some View {
        if let macro = macros.first(where: { $0.id == macroID }) ?? macros.first {
            Picker("Macro", selection: Binding(get: { macro.id }, set: { macroID = $0 })) {
                ForEach(macros) { Text($0.id).tag($0.id) }
            }
            HStack {
                Text("\(macro.steps.count) steps")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Remove Macro", role: .destructive) { macros.removeAll { $0.id == macro.id } }
                    .disabled(locked || stale)
            }
        } else {
            Text("No macros in this draft.").font(.callout).foregroundStyle(.secondary)
        }
    }

    private func describe(_ binding: RigBinding) -> String {
        let action = binding.native ?? binding.midi ?? "—"
        return "\(binding.control) → \(action) [\(binding.scope.rawValue)]"
    }

    private func load() {
        let current = shows.draftBase
        base = current
        bindings = current.document.bindings
        macros = current.document.macros
        bindingID = nil
        macroID = nil
    }

    private func stage() {
        submit(layout: source.layout, success: "Edits staged. Review conflicts, then promote.")
    }

    /// Stages the workspace layout along with any pending edits to controls and macros.
    private func stageLayout() {
        guard let reviewedLayout, reviewedLayout == workspace.layoutDocument else {
            report("Not staged: the workspace layout changed. Review it before staging.")
            return
        }
        submit(
            layout: reviewedLayout,
            success: changed ? "Layout and draft edits staged. Review, then promote."
                : "Current layout staged. Review, then promote."
        )
    }

    private func submit(layout: RigLayoutDocument?, success: String) {
        guard let base = reviewedBase, base == self.base, !locked else { return }
        do {
            try shows.stage(bindings: bindings, macros: macros, layout: layout, from: base)
            load()
            report(success)
        } catch {
            report("Not staged: \(error.localizedDescription)")
        }
    }
}

struct ShowDraftConflict: View {
    let reload: () -> Void
    @State private var confirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("The show changed. Your draft is kept for reference but cannot be applied.",
                  systemImage: "exclamationmark.triangle")
                .font(.callout)
                .foregroundStyle(.orange)
            Button("Resolve Draft…") { confirming = true }
        }
        .alert("Discard this draft and reload?", isPresented: $confirming) {
            Button("Keep Draft", role: .cancel) {}
            Button("Discard Draft and Reload", role: .destructive, action: reload)
        }
    }
}
