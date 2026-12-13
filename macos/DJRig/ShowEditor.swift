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
    @State private var loaded = false
    @State private var confirming = false
    @State private var confirmingLayout = false

    private var source: ShowDocument {
        shows.staged ?? shows.active
    }

    private var changed: Bool {
        bindings != source.bindings || macros != source.macros
    }

    private var layoutDiffers: Bool {
        source.layout != workspace.layoutDocument
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Compose").font(.subheadline.weight(.semibold))
            Text(shows.staged == nil ? "Editing the live show; changes stage as a preview."
                : "Editing the staged preview.")
                .font(.callout).foregroundStyle(.secondary)
            section("Controls (\(bindings.count))") {
                ForEach(bindings) { binding in
                    row(describe(binding)) { bindings.removeAll { $0.id == binding.id } }
                }
            }
            section("Macros (\(macros.count))") {
                ForEach(macros) { macro in
                    row(macro.id) { macros.removeAll { $0.id == macro.id } }
                }
            }
            HStack {
                Button("Stage Changes…") { confirming = true }
                    .disabled(locked || !changed)
                Button("Reset Draft") { load() }.disabled(!changed)
            }
            Button("Stage Current Layout…") { confirmingLayout = true }
                .disabled(locked || !layoutDiffers)
            if locked {
                Text("Locked: unlock the performance configuration to stage edits.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .onAppear {
            if !loaded {
                load()
            }
        }
        .onChange(of: shows.staged?.name) { _ in load() }
        .alert("Stage the current layout?", isPresented: $confirmingLayout) {
            Button("Stage") { stageLayout() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your workspace layout joins the preview with the current controls and macros. "
                + "It goes live only when you promote.")
        }
        .alert("Stage these edits?", isPresented: $confirming) {
            Button("Stage") { stage() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The edits become a preview with conflicts checked. "
                + "The live show is unchanged until you promote.")
        }
    }

    private func section(_ title: String, @ViewBuilder content: @escaping () -> some View) -> some View {
        DisclosureGroup(title) {
            VStack(alignment: .leading, spacing: 2) { content() }
        }
    }

    private func row(_ text: String, remove: @escaping () -> Void) -> some View {
        HStack {
            Text(text).font(.callout.monospaced()).lineLimit(1).truncationMode(.middle)
            Spacer()
            Button("Remove", action: remove).disabled(locked)
        }
    }

    private func describe(_ binding: RigBinding) -> String {
        let action = binding.native ?? binding.midi ?? "—"
        return "\(binding.control) → \(action) [\(binding.scope.rawValue)]"
    }

    private func load() {
        bindings = source.bindings
        macros = source.macros
        loaded = true
    }

    private func stage() {
        submit(layout: source.layout, success: "Edits staged. Review conflicts, then promote.")
    }

    /// Keeps the draft's controls and macros; only the layout is taken from the workspace.
    private func stageLayout() {
        submit(layout: workspace.layoutDocument, success: "Current layout staged. Review, then promote.")
    }

    private func submit(layout: RigLayoutDocument?, success: String) {
        do {
            try shows.stage(bindings: bindings, macros: macros, layout: layout)
            report(success)
        } catch {
            report("Not staged: \(error.localizedDescription)")
        }
    }
}
