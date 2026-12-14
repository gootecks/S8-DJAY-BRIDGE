import S8Views
import SwiftUI

/// Visual assignment editor: list, form and Learn. Files are imported and promoted in `ShowView`.
@MainActor
struct AssignmentView: View {
    @StateObject private var model: AssignmentModel
    @ObservedObject private var controls: RigControls
    @ObservedObject private var preflight: RigPreflightMonitor

    init(controls: RigControls, shows: RigShows, preflight: RigPreflightMonitor, workspace: RigWorkspace) {
        _model = StateObject(wrappedValue: AssignmentModel(
            controls: controls, shows: shows, preflight: preflight, workspace: workspace
        ))
        self.controls = controls
        self.preflight = preflight
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            toolbar
            if model.isLocked {
                Label(AssignmentError.locked.errorDescription ?? "", systemImage: "lock.fill")
                    .foregroundColor(.orange)
            }
            if let message = model.message {
                Text(message).font(.callout).foregroundColor(.secondary)
            }
            if model.draft != nil, model.draft?.fixedControl == nil {
                AssignmentForm(model: model, controls: controls)
            }
            AssignmentPanelView(model: model, controls: controls, shows: model.shows, workspace: model.workspace)
            if model.draft?.fixedControl != nil {
                AssignmentForm(model: model, controls: controls)
            }
            list
        }
        .padding()
        .onReceive(preflight.$locked) { locked in
            if locked {
                model.leave()
            }
        }
        .onDisappear { model.leave() }
    }

    private var toolbar: some View {
        HStack {
            Button("Add") { model.add() }
                .disabled(model.draft?.fixedControl != nil)
            if controls.learning {
                Button("Cancel Learn") { model.cancelLearn() }
            } else {
                Button("Learn") { model.learn() }
                    .disabled(model.draft?.fixedControl != nil)
            }
            Spacer()
            Button("Revert") { model.revert() }.disabled(!model.dirty)
            Button("Stage") { model.stage() }.disabled(!model.dirty || model.draft != nil || model.isLocked)
        }
        .disabled(model.isLocked && !controls.learning)
    }

    private var list: some View {
        List {
            if model.pending.isEmpty {
                Text("No custom assignments. Use the buttons above or press Learn.").foregroundColor(.secondary)
            }
            ForEach(model.pending) { binding in
                AssignmentRow(binding: binding, conflicted: model.conflicts.contains(binding.id))
                    .contentShape(Rectangle())
                    .onTapGesture { model.edit(binding) }
                    .contextMenu {
                        Button("Edit") { model.edit(binding) }
                        Button("Remove") { model.remove(binding) }
                    }
            }
        }
        .frame(minHeight: 160)
    }
}

private struct AssignmentRow: View {
    let binding: RigBinding
    let conflicted: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(AssignmentCatalog.label(binding.control)).fontWeight(.medium)
                Text(summary).font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            if binding.protectedOverride {
                Image(systemName: "exclamationmark.shield").help("Overrides a protected function")
            }
            if conflicted {
                Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.red)
                    .help("Another assignment uses this control, scope and match")
            }
        }
    }

    private var summary: String {
        let target = [binding.native, binding.midi].compactMap { $0 }.joined(separator: " + ")
        let match = binding.match == "*" ? "" : " \(binding.match)"
        return "\(binding.scope.rawValue)\(match) → \(target)"
    }
}

private struct AssignmentForm: View {
    @ObservedObject var model: AssignmentModel
    @ObservedObject var controls: RigControls

    private var draft: Binding<AssignmentDraft> {
        Binding(get: { model.draft ?? AssignmentDraft() }, set: { model.draft = $0 })
    }

    var body: some View {
        let current = draft.wrappedValue
        GroupBox(label: Text(current.id == nil ? "New assignment" : "Edit assignment")) {
            VStack(alignment: .leading, spacing: 8) {
                controlRow
                scopeRow(current)
                nativeRow(current)
                midiRow(current)
                if current.requiresOverride, !AssignmentCatalog.isReservedButton(current.control) {
                    Toggle("Override protected function", isOn: draft.protectedOverride)
                    Text("This control is reserved. Assigning it replaces the built-in behavior.")
                        .font(.caption).foregroundColor(.orange)
                }
                if let problem = current.problem {
                    Text(problem).font(.caption).foregroundColor(.red)
                }
                HStack {
                    Spacer()
                    Button("Cancel") { model.cancelDraft() }
                    Button(current.id == nil && current.fixedControl == nil ? "Add" : "Save") { model.saveDraft() }
                        .disabled(current.problem != nil)
                }
            }
            .padding(6)
        }
        .disabled(model.isLocked)
    }

    private var controlRow: some View {
        HStack {
            Text("Control").frame(width: 70, alignment: .leading)
            if let fixed = draft.wrappedValue.fixedControl {
                Text(AssignmentCatalog.label(fixed))
            } else {
                Picker("", selection: Binding(get: { draft.wrappedValue.control }, set: { model.setControl($0) })) {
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
            Text("Scope").frame(width: 70, alignment: .leading)
            Picker("", selection: Binding(get: { current.scope }, set: { model.setScope($0) })) {
                ForEach(RigScope.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
            }
            .labelsHidden()
            if current.scope == .page {
                Picker("", selection: draft.match) {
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
            } else {
                TextField(current.scope == .modifier ? "Modifier name" : "Match", text: draft.match)
            }
        }
    }

    private func nativeRow(_ current: AssignmentDraft) -> some View {
        HStack {
            Text("Native").frame(width: 70, alignment: .leading)
            Picker("", selection: draft.native) {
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
            Text("MIDI out").frame(width: 70, alignment: .leading)
            Toggle("", isOn: Binding(
                get: { !current.midi.isEmpty },
                set: { draft.midi.wrappedValue = $0 ? AssignmentMidi().text : "" }
            )).labelsHidden()
            if let value = parsed {
                Picker("", selection: Binding(get: { value.kind }, set: { setMidi(value, kind: $0) })) {
                    ForEach(AssignmentMidi.Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden().frame(width: 80)
                Stepper("Ch \(value.channel)", value: Binding(
                    get: { value.channel }, set: { setMidi(value, channel: $0) }
                ), in: 1 ... 16)
                Stepper("No \(value.number)", value: Binding(
                    get: { value.number }, set: { setMidi(value, number: $0) }
                ), in: 0 ... 127)
            } else if !current.midi.isEmpty {
                Text(current.midi).font(.caption).foregroundColor(.red)
            }
        }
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
