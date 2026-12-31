import S8Views
import SwiftUI

/// The physical order of the display buttons, with the two NI slots visible but not selectable.
@MainActor
struct AssignmentPanelView: View {
    @ObservedObject var model: AssignmentModel
    @ObservedObject var controls: RigControls
    @ObservedObject var shows: RigShows
    @ObservedObject var workspace: RigWorkspace
    let scroll: ScrollViewProxy?
    @State private var side = PanelSide.left
    @State private var slot = 2

    private enum ScrollTarget: Hashable {
        case editor
    }

    var body: some View {
        let preview = model.pendingEffective
        let overridden = Set(preview.bindings.map(\.control))
        let page = workspace.page(side)
        return RigSection("S8 Display Buttons", systemImage: "rectangle.split.3x1") {
            Picker("Display", selection: $side) {
                Text("Left Display").tag(PanelSide.left)
                Text("Right Display").tag(PanelSide.right)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .disabled(model.draft?.fixedControl != nil)
            HStack(alignment: .top, spacing: 16) {
                edge("Left Edge", slots: 1 ... 4, page: page, overridden: overridden)
                edge("Right Edge", slots: 5 ... 8, page: page, overridden: overridden)
            }
            Divider()
            selection(in: preview, page: page)
        }
        .onChange(of: model.draft?.fixedControl) { value in
            guard let value, let button = AssignmentCatalog.displayButton(value) else { return }
            side = button.side
            slot = button.slot
        }
    }

    private func edge(_ title: String, slots: ClosedRange<Int>, page: RigPage, overridden: Set<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            ForEach(slots, id: \.self) { number in
                let overridden = overridden.contains("\(side.workspaceName).button.\(number)")
                slotTile(number, page: page, overridden: overridden)
                    .frame(minHeight: 24, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var control: String {
        "\(side.workspaceName).button.\(slot)"
    }

    @ViewBuilder
    private func slotTile(_ number: Int, page: RigPage, overridden: Bool) -> some View {
        if let defaults = AssignmentCatalog.displayButtonDefaultLabel(number, on: page) {
            Button {
                slot = number
            } label: {
                HStack(spacing: 6) {
                    slotNumber(number)
                    Text(defaults)
                    Spacer(minLength: 0)
                    if overridden {
                        Image(systemName: "slider.horizontal.3")
                            .accessibilityLabel("Has overrides")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.bordered)
            .background(
                number == slot ? Color.accentColor.opacity(0.25) : Color.clear,
                in: RoundedRectangle(cornerRadius: 6)
            )
            .disabled(model.draft?.fixedControl != nil)
            .accessibilityAddTraits(number == slot ? .isSelected : [])
        } else {
            HStack(spacing: 6) {
                slotNumber(number)
                Text(number == 1 ? "NI Color" : "NI Template")
                Spacer(minLength: 0)
                Text("Reserved").font(.caption)
            }
            .padding(.horizontal, 8)
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Button \(number), \(number == 1 ? "NI Color" : "NI Template"), reserved")
            .help(number == 1 ? "Native Instruments color settings" : "Native Instruments template switching")
        }
    }

    private func slotNumber(_ number: Int) -> some View {
        Text("\(number)")
            .monospacedDigit()
            .frame(width: 16, alignment: .leading)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func selection(in preview: ShowDocument, page: RigPage) -> some View {
        if let defaults = AssignmentCatalog.displayButtonDefaultLabel(slot, on: page) {
            let live = resolved(in: shows.resolved, page: page)
            let staged = shows.staged.map { resolved(in: $0.effective, page: page) }
            let pending = resolved(in: preview, page: page)
            let overrides = preview.bindings.filter { $0.control == control }
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(AssignmentCatalog.label(control)).font(.headline)
                    Text("\(page.title.capitalized) page · Default: \(defaults)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(overrides.isEmpty ? "Change…" : "Add Override…") { model.editDisplayButton(slot, on: side) }
                    .disabled(model.isLocked || model.draft != nil)
            }
            VStack(alignment: .leading, spacing: 4) {
                actionRow("Live", value: summary(live, defaults: defaults))
                if let staged {
                    actionRow("Staged", value: summary(staged, defaults: defaults))
                }
                if hasPendingChanges {
                    actionRow("Pending", value: summary(pending, defaults: defaults))
                }
            }
            .font(.callout)
            if let draft = model.draft, draft.fixedControl == control {
                AssignmentForm(model: model, controls: controls)
                    .id(ScrollTarget.editor)
                    .onAppear { revealEditor() }
                    .onChange(of: model.editorRequest) { _ in revealEditor() }
            }
            ForEach(overrides) { binding in
                Divider()
                overrideRow(binding)
            }
        }
    }

    private func revealEditor() {
        guard let scroll else { return }
        // Wait for the newly inserted form to register its scroll target.
        DispatchQueue.main.async {
            scroll.scrollTo(ScrollTarget.editor, anchor: .top)
        }
    }

    private func actionRow(_ title: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .foregroundStyle(.secondary)
                .frame(width: 62, alignment: .leading)
            Text(value)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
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
            if model.isLocked {
                Label("Unlock to edit", systemImage: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Button(local ? "Edit…" : "Customize…") { model.editDisplayButton(slot, on: side, binding: binding) }
                    .disabled(model.draft != nil)
                if local {
                    Button("Reset") { model.remove(binding) }
                        .disabled(model.draft != nil)
                        .help("Remove just this override. Other scopes or the default may still apply.")
                }
            }
        }
    }
}
