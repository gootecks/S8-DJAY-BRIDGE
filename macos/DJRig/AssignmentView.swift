import S8Views
import SwiftUI

/// Visual assignment editor: list, form and Learn. Files are imported and promoted in `ShowView`.
@MainActor
struct AssignmentView: View {
    @StateObject private var model: AssignmentModel
    @ObservedObject private var controls: RigControls
    @ObservedObject private var preflight: RigPreflightMonitor
    private let scroll: ScrollViewProxy?

    private enum ScrollTarget: Hashable {
        case newEditor
        case binding(String)
    }

    init(
        controls: RigControls,
        shows: RigShows,
        preflight: RigPreflightMonitor,
        workspace: RigWorkspace,
        scroll: ScrollViewProxy? = nil
    ) {
        _model = StateObject(wrappedValue: AssignmentModel(
            controls: controls, shows: shows, preflight: preflight, workspace: workspace
        ))
        self.controls = controls
        self.preflight = preflight
        self.scroll = scroll
    }

    var body: some View {
        let draft = model.draft
        let formAtTop = draft != nil && draft?.fixedControl == nil && !model.pending.contains { $0.id == draft?.id }
        VStack(alignment: .leading, spacing: 12) {
            toolbar
            if model.isLocked {
                Label(AssignmentError.locked.errorDescription ?? "", systemImage: "lock.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }
            if let message = model.message {
                Text(message).font(.callout).foregroundStyle(.secondary)
            }
            if formAtTop {
                AssignmentForm(model: model, controls: controls)
                    .id(ScrollTarget.newEditor)
            }
            list
            AssignmentPanelView(
                model: model, controls: controls, shows: model.shows, workspace: model.workspace, scroll: scroll
            )
            DisclosureGroup("Staging and promotion") {
                Text("Stage changes to preview them. Then review and promote the staged show in Shows to make it live.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
        }
        .preference(key: RigDraftKey.self, value: model.hasUnstagedWork ? "assignment edits" : "")
        .onChange(of: model.editorRequest) { _ in
            guard let scroll, let draft = model.draft, draft.fixedControl == nil else { return }
            let target: ScrollTarget = formAtTop ? .newEditor : draft.id.map(ScrollTarget.binding) ?? .newEditor
            DispatchQueue.main.async {
                scroll.scrollTo(target, anchor: .top)
            }
        }
        .onReceive(preflight.$locked) { locked in
            if locked, controls.learning {
                model.cancelLearn()
            }
        }
        .onDisappear { model.leave() }
    }

    private var toolbar: some View {
        HStack {
            Button("Add") { model.add() }
                .disabled(model.draft != nil)
                .operatorTarget("assignment-add")
            if controls.learning {
                Button("Cancel Learn") { model.cancelLearn() }
                    .operatorTarget("assignment-learn")
            } else {
                Button("Learn") { model.learn() }
                    .disabled(model.draft?.fixedControl != nil)
                    .operatorTarget("assignment-learn")
            }
            Spacer()
            if model.dirty {
                RigStatus("Unstaged changes", color: .orange)
            } else if model.draft != nil {
                RigStatus("Open draft", color: .orange)
            } else if model.staged {
                RigStatus("Staged")
            }
            Button("Revert") { model.revert() }
                .disabled(!model.dirty)
            Button("Stage") { model.stage() }
                .buttonStyle(.borderedProminent)
                .disabled(!model.dirty || model.draft != nil || model.isLocked)
        }
        .disabled(model.isLocked && !controls.learning)
    }

    private var list: some View {
        let conflicts = model.conflicts
        return RigSection("Custom Assignments", systemImage: "slider.horizontal.3") {
            if model.pending.isEmpty {
                Text("No custom assignments yet. Add one or use Learn to pick a control.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            LazyVStack(alignment: .leading, spacing: 8) {
                ForEach(model.pending) { binding in
                    VStack(alignment: .leading, spacing: 8) {
                        Divider()
                        Button {
                            model.edit(binding)
                        } label: {
                            AssignmentRow(
                                binding: binding, conflicted: conflicts.contains(binding.id), locked: model.isLocked
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(model.draft != nil && !model.isLocked)
                        .contextMenu {
                            Button("Edit") { model.edit(binding) }
                                .disabled(model.isLocked || model.draft != nil)
                            Button("Remove", role: .destructive) { model.remove(binding) }
                                .disabled(model.isLocked || model.draft != nil)
                        }
                        if let draft = model.draft, draft.id == binding.id, draft.fixedControl == nil {
                            AssignmentForm(model: model, controls: controls)
                        }
                    }
                    .id(ScrollTarget.binding(binding.id))
                }
            }
        }
    }
}

private struct AssignmentRow: View {
    let binding: RigBinding
    let conflicted: Bool
    let locked: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(AssignmentCatalog.label(binding.control)).fontWeight(.medium)
                Text(summary).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if binding.protectedOverride {
                Image(systemName: "exclamationmark.shield")
                    .accessibilityLabel("Overrides a protected function")
                    .help("Overrides a protected function")
            }
            if conflicted {
                Label("Conflict", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .help("Another assignment uses this control, scope and match")
            }
            if locked {
                Label("Unlock to edit", systemImage: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
    }

    private var summary: String {
        let target = [binding.native, binding.midi].compactMap { $0 }.joined(separator: " + ")
        let match = binding.match == "*" ? "" : " \(binding.match)"
        return "\(binding.scope.rawValue)\(match) → \(target)"
    }
}

@MainActor
struct AssignmentForm: View {
    @ObservedObject var model: AssignmentModel
    @ObservedObject var controls: RigControls

    private var draft: Binding<AssignmentDraft> {
        Binding(get: { model.draft ?? AssignmentDraft() }, set: { model.draft = $0 })
    }

    var body: some View {
        let current = draft.wrappedValue
        RigSection(current.id == nil ? "New Assignment" : "Edit Assignment") {
            controlRow
            scopeRow(current)
            nativeRow(current)
            midiRow(current)
            if current.requiresOverride, !AssignmentCatalog.isReservedButton(current.control) {
                Toggle("Override protected function", isOn: draft.protectedOverride)
                Text("This control is reserved. Assigning it replaces the built-in behavior.")
                    .font(.caption).foregroundStyle(.orange)
            }
            if let problem = current.problem {
                Label(problem, systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Cancel") { model.cancelDraft() }
                Button(current.id == nil && current.fixedControl == nil ? "Add" : "Save") { model.saveDraft() }
                    .buttonStyle(.borderedProminent)
                    .disabled(current.problem != nil)
            }
        }
        .disabled(model.isLocked)
    }

    private var controlRow: some View {
        HStack {
            fieldLabel("Control")
            if let fixed = draft.wrappedValue.fixedControl {
                Text(AssignmentCatalog.label(fixed))
                    .accessibilityLabel("Control: \(AssignmentCatalog.label(fixed))")
            } else {
                Picker("Control", selection: Binding(
                    get: { draft.wrappedValue.control }, set: { model.setControl($0) }
                )) {
                    if draft.wrappedValue.control.isEmpty {
                        Text("Choose…").tag("")
                    }
                    let selected = draft.wrappedValue.control
                    if !AssignmentCatalog.controls.contains(selected), !selected.isEmpty {
                        Text(AssignmentCatalog.label(selected)).tag(selected)
                    }
                    ForEach(AssignmentCatalog.controls, id: \.self) { Text(AssignmentCatalog.label($0)).tag($0) }
                }
                .labelsHidden()
                Button(controls.learning ? "Listening…" : "Learn") { model.learn() }
                    .disabled(controls.learning || model.isLocked)
            }
        }
    }

    private func scopeRow(_ current: AssignmentDraft) -> some View {
        HStack {
            fieldLabel("Scope")
            Picker("Scope", selection: Binding(get: { current.scope }, set: { model.setScope($0) })) {
                ForEach(RigScope.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
            }
            .labelsHidden()
            .frame(width: 125)
            if current.scope == .page {
                Picker("Page", selection: draft.match) {
                    if !RigPage.allCases.map(\.rawValue).contains(current.match) {
                        Text(current.match.isEmpty ? "Choose…" : current.match).tag(current.match)
                    }
                    ForEach(RigPage.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
                }
                .labelsHidden()
            } else if current.scope == .device {
                Picker("Device", selection: draft.match) {
                    Text("All inputs").tag("*")
                    let equipment = model.shows.knownEquipment.union(model.current.effective.equipment.map(\.id))
                    ForEach(equipment.sorted(), id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
            } else {
                TextField(current.scope == .modifier ? "Modifier name" : "Match", text: draft.match)
            }
        }
    }

    private func nativeRow(_ current: AssignmentDraft) -> some View {
        HStack {
            fieldLabel("Native")
            Picker("Native action", selection: draft.native) {
                Text("None").tag("")
                let choices = AssignmentCatalog.nativeChoices(
                    control: current.control, macros: model.current.effective.macros, current: current.native
                )
                ForEach(choices, id: \.self) { Text(AssignmentCatalog.actionLabel($0)).tag($0) }
            }
            .labelsHidden()
        }
    }

    private func midiRow(_ current: AssignmentDraft) -> some View {
        let parsed = AssignmentMidi(current.midi)
        return HStack {
            fieldLabel("MIDI out")
            Toggle("MIDI output", isOn: Binding(
                get: { !current.midi.isEmpty },
                set: { draft.midi.wrappedValue = $0 ? AssignmentMidi().text : "" }
            )).labelsHidden()
            if let value = parsed {
                Picker("MIDI message", selection: Binding(get: { value.kind }, set: { setMidi(value, kind: $0) })) {
                    ForEach(AssignmentMidi.Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden().frame(width: 80)
                Stepper("Channel \(value.channel)", value: Binding(
                    get: { value.channel }, set: { setMidi(value, channel: $0) }
                ), in: 1 ... 16)
                Stepper("Number \(value.number)", value: Binding(
                    get: { value.number }, set: { setMidi(value, number: $0) }
                ), in: 0 ... 127)
            } else if !current.midi.isEmpty {
                Text(current.midi).font(.caption).foregroundStyle(.red)
            }
        }
    }

    private func fieldLabel(_ label: String) -> some View {
        Text(label)
            .frame(width: 70, alignment: .leading)
            .accessibilityHidden(true)
    }

    private func setMidi(
        _ value: AssignmentMidi,
        kind: AssignmentMidi.Kind? = nil,
        channel: Int? = nil,
        number: Int? = nil
    ) {
        var next = value
        next.kind = kind ?? value.kind
        next.channel = channel ?? value.channel
        next.number = number ?? value.number
        draft.midi.wrappedValue = next.text
    }
}
