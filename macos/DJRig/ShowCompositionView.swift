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
        let live: ShowDocument
        let staged: ShowDocument?
    }

    private var isLocked: Bool {
        locked || shows.isLocked()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Compose a show").font(.subheadline.weight(.semibold))
            Text("Later layers override earlier assignments with the same ID: Rig → Venue → Profile → Workspace.")
                .font(.callout).foregroundStyle(.secondary)
            layerShelf
            saveForm
            ShowModuleEditor(shows: shows, locked: isLocked, report: report)
            TextField("Show name", text: $showName)
            Button("Preview Composition") { preview() }
                .disabled(choices.isEmpty || trimmed(showName).isEmpty)
                .accessibilityIdentifier("show-composition-preview")
            if let review = session.current {
                ShowPreviewDetails(preview: review.preview, expanded: true)
                Button("Stage Composition…") { confirmStage = true }
                    .disabled(!session.canStage(locked: isLocked))
                    .accessibilityIdentifier("show-composition-stage")
                if isLocked {
                    Text("Performance Lock is on. Unlock in Devices to stage this composition.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            if !errorMessage.isEmpty {
                Text(errorMessage).font(.callout).foregroundStyle(.red)
            }
        }
        .onAppear(perform: refreshShelf)
        .onChange(of: showName) { _ in invalidate() }
        .onChange(of: shows.active) { _ in invalidate() }
        .onChange(of: shows.staged) { _ in invalidate() }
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

    private var layerShelf: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), alignment: .topLeading)], alignment: .leading) {
            ForEach(ShowLayerKind.allCases, id: \.self) { kind in
                VStack(alignment: .leading, spacing: 4) {
                    Text(kind.rawValue.capitalized).font(.callout.weight(.semibold))
                    if let names = recordNames[kind], !names.isEmpty {
                        Picker(kind.rawValue.capitalized, selection: selection(for: kind)) {
                            Text("None").tag("")
                            ForEach(names, id: \.self) { Text($0).tag($0) }
                        }
                        .pickerStyle(.radioGroup)
                        .labelsHidden()
                        .accessibilityIdentifier("show-layer-\(kind.rawValue)")
                    } else {
                        Text("No saved layers").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var saveForm: some View {
        DisclosureGroup("Save a reusable layer from the \(shows.staged == nil ? "live show" : "staged show")") {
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
            .disabled(isLocked)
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

    private func saveLayer() {
        guard !isLocked else {
            errorMessage = ShowError.locked.localizedDescription
            return
        }
        let name = trimmed(layerName)
        do {
            try shows.saveLayer(layerKind, name: name)
            layerName = ""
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
            session.current = Review(preview: preview, live: shows.active, staged: shows.staged)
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
            let current = try shows.composition(choices, name: trimmed(showName))
            guard current == review.preview.document, shows.active == review.live, shows.staged == review.staged else {
                invalidate()
                errorMessage = "The show or selected layers changed. Preview the composition again before staging."
                return
            }
            try shows.stageComposition(current)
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
    @Environment(\.showLocalLayout) private var localLayout
    @State private var changesExpanded: Bool
    @State private var assignmentsExpanded: Bool

    init(preview: ShowPreview, expanded: Bool = false) {
        self.preview = preview
        _changesExpanded = State(initialValue: expanded)
        _assignmentsExpanded = State(initialValue: expanded)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            let document = preview.document
            Text("\(document.name) · Profile \(document.profile) · Workspace \(document.workspace)")
                .font(.callout.weight(.semibold))
            if !preview.document.base.isEmpty {
                let layers = preview.document.base.map(\.name).joined(separator: " → ")
                Text("Layers: \(layers)").font(.callout).foregroundStyle(.secondary)
            }
            if preview.problems.isEmpty {
                ShowModulePreview(show: document.effective, localLayout: localLayout)
                Text("No conflicts.").font(.callout).foregroundStyle(.secondary)
            } else {
                Text("Conflicts and validation issues").font(.callout.weight(.semibold))
                lines(preview.problems).foregroundStyle(.orange)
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
