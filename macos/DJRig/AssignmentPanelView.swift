import S8Views
import SwiftUI

/// The physical order of the display buttons, with the two NI slots visible but not selectable.
@MainActor
struct AssignmentPanelView: View {
    @ObservedObject var model: AssignmentModel
    @ObservedObject var controls: RigControls
    @ObservedObject var shows: RigShows
    @ObservedObject var workspace: RigWorkspace
    @State private var side = PanelSide.left
    @State private var slot = 2

    var body: some View {
        let preview = model.pendingEffective
        let overridden = Set(preview.bindings.map(\.control))
        return GroupBox("S8 Display Buttons") {
            VStack(alignment: .leading, spacing: 10) {
                Picker("Display", selection: $side) {
                    Text("Left").tag(PanelSide.left)
                    Text("Right").tag(PanelSide.right)
                }
                .pickerStyle(.segmented)
                .disabled(model.draft?.fixedControl != nil)
                HStack(spacing: 16) {
                    edge(1 ... 4, overridden: overridden)
                    edge(5 ... 8, overridden: overridden)
                }
                selection(in: preview)
                Text("Save the assignment, click Stage, then choose Shows → Promote to make it live.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(6)
        }
        .onChange(of: model.draft?.fixedControl) { value in
            guard let value, let button = AssignmentCatalog.displayButton(value) else { return }
            side = button.side
            slot = button.slot
        }
    }

    private func edge(_ slots: ClosedRange<Int>, overridden: Set<String>) -> some View {
        VStack(spacing: 4) {
            ForEach(slots, id: \.self) { number in
                slotTile(number, overridden: overridden.contains("\(side.workspaceName).button.\(number)"))
                    .frame(height: 24)
            }
        }
    }

    private var control: String {
        "\(side.workspaceName).button.\(slot)"
    }

    private func slotTile(_ number: Int, overridden: Bool) -> some View {
        let prefix = "\(number) · "
        return Group {
            if let action = RigControls.displayButtonActions[number] {
                Button {
                    slot = number
                } label: {
                    HStack(spacing: 4) {
                        Text(prefix + AssignmentCatalog.actionLabel(action))
                        if overridden {
                            Image(systemName: "slider.horizontal.3")
                                .accessibilityLabel("Has overrides")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .background(
                    number == slot ? Color.accentColor.opacity(0.25) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 6)
                )
                .disabled(model.draft?.fixedControl != nil)
                .accessibilityAddTraits(number == slot ? .isSelected : [])
            } else {
                HStack {
                    Text(prefix + (number == 1 ? "NI Color" : "NI Template"))
                    Text("Reserved").font(.caption)
                }
                .foregroundStyle(.secondary)
                .accessibilityLabel("Button \(number), reserved for Native Instruments")
                .help(number == 1 ? "Native Instruments color settings" : "Native Instruments template switching")
            }
        }
    }

    @ViewBuilder
    private func selection(in preview: ShowDocument) -> some View {
        if let action = RigControls.displayButtonActions[slot] {
            let defaults = AssignmentCatalog.actionLabel(action)
            let page = workspace.page(side)
            let live = resolved(in: shows.resolved, page: page)
            let staged = shows.staged.map { resolved(in: $0.effective, page: page) }
            let pending = resolved(in: preview, page: page)
            let overrides = preview.bindings.filter { $0.control == control }
            HStack {
                Text("\(AssignmentCatalog.label(control)) · Default: \(defaults)").fontWeight(.medium)
                Spacer()
                Button(overrides.isEmpty ? "Change…" : "Add Override…") { model.editDisplayButton(slot, on: side) }
                    .disabled(model.isLocked || model.draft != nil)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("When pressed on \(page.title.capitalized):")
                Text("Live: \(summary(live, defaults: defaults))")
                if let staged {
                    Text("Staged: \(summary(staged, defaults: defaults))")
                }
                if hasPendingChanges {
                    Text("Pending: \(summary(pending, defaults: defaults))")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            ForEach(overrides) { binding in
                overrideRow(binding)
            }
        }
    }

    private var hasPendingChanges: Bool {
        model.pending.filter { $0.control == control } != model.current.bindings.filter { $0.control == control }
    }

    private func resolved(in show: ShowDocument, page: RigPage) -> RigBinding? {
        AssignmentCatalog.resolve(control, in: show, page: page, modifiers: controls.modifiers)
    }

    private func summary(_ binding: RigBinding?, defaults: String) -> String {
        guard let binding else { return "\(defaults) (default)" }
        return "\(AssignmentCatalog.targetLabel(binding)) (\(scopeLabel(binding)))"
    }

    private func scopeLabel(_ binding: RigBinding) -> String {
        let scope = binding.scope.rawValue.capitalized
        if binding.match == "*" {
            return "\(scope): any"
        }
        let page = binding.scope == .page ? RigPage(rawValue: binding.match)?.title.capitalized : nil
        return "\(scope): \(page ?? binding.match)"
    }

    private func overrideRow(_ binding: RigBinding) -> some View {
        let local = model.pending.contains { $0.id == binding.id }
        let state = if !local {
            "Inherited override"
        } else if model.current.bindings.contains(binding) {
            shows.staged == nil ? "Live override" : "Staged override"
        } else {
            "Pending override"
        }
        return HStack {
            VStack(alignment: .leading) {
                Text(AssignmentCatalog.targetLabel(binding))
                Text("\(state) · \(scopeLabel(binding))").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button(local ? "Edit…" : "Customize…") { model.editDisplayButton(slot, on: side, binding: binding) }
                .disabled(model.draft != nil)
            if local {
                Button("Reset") { model.remove(binding) }
                    .disabled(model.draft != nil)
                    .help("Remove just this override. Other scopes or the default may still apply.")
            }
        }
        .disabled(model.isLocked)
    }
}
