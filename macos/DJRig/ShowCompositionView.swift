import SwiftUI

@MainActor
struct ShowCompositionView: View {
    @ObservedObject var shows: RigShows
    let locked: Bool
    let report: (String) -> Void

    @State private var recordNames: [ShowLayerKind: [String]] = [:]
    @State private var choices: [ShowLayerKind: String] = [:]
    @State private var showName = ""
    @State private var layerKind: ShowLayerKind = .rig
    @State private var layerName = ""
    @State private var layerBase: RigShows.DraftBase?
    @StateObject var session = ReviewSession()
    @State private var confirmStage = false
    @State private var errorMessage = ""

    final class ReviewSession: ObservableObject {
        @Published fileprivate(set) var current: Review?

        func canStage(locked: Bool) -> Bool {
            !locked && current?.preview.canApply == true
        }
    }

    struct Review {
        let preview: ShowPreview
        let base: RigShows.DraftBase
    }

    private var isLocked: Bool {
        locked || shows.isLocked()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Compose a show")
                .font(.subheadline.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text("Choose layers in order. Later layers override assignments with the same ID.")
                .font(.callout).foregroundStyle(.secondary)
            layerShelf
            saveForm
            TextField("Show name", text: $showName)
            Button("Preview Composition") { preview() }
                .disabled(choices.isEmpty || trimmed(showName).isEmpty)
                .accessibilityIdentifier("show-composition-preview")
            if !errorMessage.isEmpty {
                Label(errorMessage, systemImage: "exclamationmark.circle")
                    .font(.callout).foregroundStyle(.red)
            }
            if let review = session.current {
                reviewSection(review)
            }
        }
        .preference(
            key: RigDraftKey.self,
            value: !showName.isEmpty || !choices.isEmpty || !layerName.isEmpty ? "show composition or layer draft" : ""
        )
        .onAppear {
            if layerBase == nil {
                layerBase = shows.draftBase
            }
            refreshShelf()
        }
        .onChange(of: showName) { _ in invalidate() }
        .onChange(of: shows.draftBase) { next in
            if layerName.isEmpty {
                layerBase = next
            }
            if session.current != nil {
                invalidate()
                errorMessage = "The show changed. Preview the composition again before staging."
            }
        }
        .onChange(of: locked) {
            if $0 {
                confirmStage = false
            }
        }
        .alert("Stage this composition?", isPresented: $confirmStage) {
            Button("Stage", action: stage)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This replaces the staged preview, if any. The live show does not change.")
        }
    }

    private func reviewSection(_ review: Review) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            HStack {
                RigStatus("Composition preview")
                Spacer()
                Button("Stage Composition…") { confirmStage = true }
                    .buttonStyle(.borderedProminent)
                    .disabled(!session.canStage(locked: isLocked))
                    .accessibilityIdentifier("show-composition-stage")
            }
            if isLocked {
                Text("Use Unlock… at the top of Setup to stage this composition.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            ShowPreviewDetails(preview: review.preview, expanded: true)
        }
    }

    private var layerShelf: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 186), alignment: .topLeading)], alignment: .leading) {
            ForEach(ShowLayerKind.allCases, id: \.self) { kind in
                VStack(alignment: .leading, spacing: 4) {
                    Text(kind.rawValue.capitalized).font(.callout.weight(.semibold))
                    if let names = recordNames[kind], !names.isEmpty {
                        layerPicker(kind, names: names)
                    } else {
                        Text("No saved layers").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func layerPicker(_ kind: ShowLayerKind, names: [String]) -> some View {
        let picker = Picker(kind.rawValue.capitalized, selection: selection(for: kind)) {
            Text("None").tag("")
            ForEach(names, id: \.self) { Text($0).tag($0) }
        }
        return Group {
            if names.count <= 3 {
                picker.pickerStyle(.radioGroup)
            } else {
                picker.pickerStyle(.menu)
            }
        }
        .labelsHidden()
        .accessibilityIdentifier("show-layer-\(kind.rawValue)")
    }

    private var saveForm: some View {
        let base = layerBase ?? shows.draftBase
        let stale = base != shows.draftBase
        return DisclosureGroup("Save a reusable layer from the \(base.staged == nil ? "live show" : "staged show")") {
            if stale {
                ShowDraftConflict(reload: resetLayer)
            }
            VStack(alignment: .leading, spacing: 6) {
                Picker("Layer kind", selection: $layerKind) {
                    ForEach(ShowLayerKind.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }
                TextField("Layer name", text: $layerName)
                Text("Use up to 29 letters, digits, spaces, dots, underscores or hyphens;"
                    + " start with a letter or digit.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Save Layer", action: saveLayer).disabled(trimmed(layerName).isEmpty)
            }
            .disabled(isLocked || stale)
        }
    }

    private func selection(for kind: ShowLayerKind) -> Binding<String> {
        Binding(get: { choices[kind] ?? "" }, set: { newValue in
            choices[kind] = newValue.isEmpty ? nil : newValue
            invalidate()
        })
    }

    private func invalidate() {
        session.current = nil
        confirmStage = false
        errorMessage = ""
    }

    private func trimmed(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func refreshShelf() {
        do {
            var refreshed: [ShowLayerKind: [String]] = [:]
            for kind in ShowLayerKind.allCases {
                refreshed[kind] = try shows.layerNames(kind)
            }
            recordNames = refreshed
            let available = choices.filter { refreshed[$0.key]?.contains($0.value) == true }
            if available != choices {
                choices = available
                invalidate()
            }
        } catch {
            recordNames = [:]
            choices = [:]
            invalidate()
            errorMessage = "Could not load the layer shelf: \(error.localizedDescription)"
        }
    }

    private func resetLayer() {
        layerName = ""
        layerKind = .rig
        layerBase = shows.draftBase
    }

    private func saveLayer() {
        guard !isLocked else {
            errorMessage = ShowError.locked.localizedDescription
            return
        }
        guard let layerBase else { return }
        let name = trimmed(layerName)
        do {
            try shows.checkDraftBase(layerBase)
            try shows.saveLayer(layerKind, name: name)
            resetLayer()
            errorMessage = ""
            report("Saved \(layerKind.rawValue) layer “\(name)”.")
            refreshShelf()
        } catch {
            errorMessage = "Could not save the layer: \(error.localizedDescription)"
        }
    }

    private func preview() {
        invalidate()
        do {
            let document = try shows.composition(choices, name: trimmed(showName))
            let preview = ShowPreview(document: document, shows: shows)
            session.current = Review(preview: preview, base: shows.draftBase)
            report("")
        } catch {
            errorMessage = "Could not preview the composition: \(error.localizedDescription)"
        }
    }

    private func stage() {
        guard !isLocked else {
            errorMessage = ShowError.locked.localizedDescription
            return
        }
        guard let review = session.current, review.preview.canApply else { return }
        do {
            try shows.checkDraftBase(review.base)
            let current = try shows.composition(choices, name: trimmed(showName))
            guard current == review.preview.document else {
                invalidate()
                errorMessage = "The show or selected layers changed. Preview the composition again before staging."
                return
            }
            try shows.stageComposition(current)
            showName = ""
            choices = [:]
            invalidate()
            report("Composition staged. Review the staged show before promoting it.")
        } catch {
            invalidate()
            errorMessage = "Could not stage the composition: \(error.localizedDescription)"
        }
    }
}

struct ShowPreviewDetails: View {
    let preview: ShowPreview
    private let showsName: Bool
    @Environment(\.showLocalLayout) private var localLayout
    @State private var changesExpanded: Bool
    @State private var assignmentsExpanded: Bool

    init(preview: ShowPreview, expanded: Bool = false, showsName: Bool = true) {
        self.preview = preview
        self.showsName = showsName
        _changesExpanded = State(initialValue: expanded)
        _assignmentsExpanded = State(initialValue: expanded)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            let document = preview.document
            if showsName {
                Text(document.name)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
            }
            Text("Profile \(document.profile) · Workspace \(document.workspace)")
                .font(.callout).foregroundStyle(.secondary)
            if !preview.document.base.isEmpty {
                let layers = preview.document.base.map(\.name).joined(separator: " → ")
                Text("Layers: \(layers)").font(.callout).foregroundStyle(.secondary)
            }
            if preview.problems.isEmpty {
                RigStatus("No conflicts", color: .green)
            } else {
                Label("Conflicts and validation issues", systemImage: "exclamationmark.triangle")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.orange)
                lines(preview.problems)
            }
            if !preview.openSlots.isEmpty {
                Text("Unresolved equipment: \(preview.openSlots.joined(separator: ", "))")
                    .font(.callout).foregroundStyle(.orange)
            }
            if preview.changes.isEmpty {
                Text("No assignment changes from the live show.").font(.callout).foregroundStyle(.secondary)
            } else {
                DisclosureGroup(
                    "Assignment changes and overrides (\(preview.changes.count))", isExpanded: $changesExpanded
                ) {
                    lines(preview.changes)
                }
            }
            DisclosureGroup(
                "Effective assignments and sources (\(preview.assignments.count))", isExpanded: $assignmentsExpanded
            ) {
                lines(preview.assignments)
            }
            if preview.problems.isEmpty {
                ShowModulePreview(show: document.effective, localLayout: localLayout)
            }
        }
    }

    private func lines(_ values: [String]) -> some View {
        LazyVStack(alignment: .leading, spacing: 2) {
            ForEach(values.indices, id: \.self) { index in
                Text(values[index]).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
