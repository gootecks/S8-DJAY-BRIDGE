import S8Views
import SwiftUI

/// Sheet for editing a rig layout document: the base layout and the optional left and right overrides.
/// Preview, imports and shelf operations edit a draft; only Apply changes the performing layout.
@MainActor
struct LayoutStudio: View {
    @ObservedObject var model: RigModel
    @ObservedObject var workspace: RigWorkspace
    private let libraryStore: LayoutLibraryStore?
    @Environment(\.dismiss) private var dismiss
    @State private var draft: RigLayoutDocument
    @State private var library = LayoutLibrary()
    @State private var themeName = ""
    @State private var target = Target.base
    @State private var section = Section.page
    @State private var basePreviewSide: PanelSide = .left
    @State private var page: RigPage?
    @State private var simulation: LayoutPreviewSimulation
    @State private var feedback: String?
    @State private var status: String?
    @State private var failures: [String] = []

    enum Target: String, CaseIterable, Identifiable {
        case base = "Base", left = "Left", right = "Right"

        var id: String {
            rawValue
        }

        var key: String? {
            switch self {
            case .base: nil
            case .left: "left"
            case .right: "right"
            }
        }
    }

    private enum Section: String, CaseIterable {
        case page = "Page", regions = "Regions", shelf = "Shelf"
    }

    init(
        model: RigModel, workspace: RigWorkspace, libraryStore: LayoutLibraryStore? = nil,
        initialSimulation: LayoutPreviewSimulation = .none
    ) {
        self.model = model
        self.workspace = workspace
        self.libraryStore = libraryStore
        _draft = State(initialValue: workspace.layoutDocument)
        _simulation = State(initialValue: initialSimulation)
    }

    private var previewSide: PanelSide {
        switch target {
        case .base: basePreviewSide
        case .left: .left
        case .right: .right
        }
    }

    /// The effective layout of the selected target; writing a side target stores it as that side's override.
    private var current: RigPageLayout {
        get { target.key.flatMap { draft.surfaces[$0] } ?? draft.layout }
        nonmutating set {
            if let key = target.key {
                draft.surfaces[key] = newValue
            } else {
                draft.layout = newValue
            }
        }
    }

    private var allProblems: [String] {
        draft.problems()
    }

    private var store: LayoutLibraryStore {
        get throws { try libraryStore ?? .local() }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Layout Studio").font(.title2.bold())
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    preview
                    messages
                }
                .frame(width: 480)
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Inspector", selection: $section) {
                        ForEach(Section.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    ScrollView {
                        controls.padding(.trailing, 8)
                    }
                }
                .frame(width: 326)
            }
            .frame(height: 424)
            Divider()
            HStack {
                if model.isLocked {
                    Label("Performance locked. Layout changes are paused.", systemImage: "lock.fill")
                        .font(.callout)
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Apply") { apply() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.isLocked || !allProblems.isEmpty)
            }
        }
        .padding(16)
        .onAppear(perform: loadLibrary)
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 6) {
            if simulation.isSimulated {
                Text("SIMULATION: invented deck and list data")
                    .font(.caption.bold())
                    .padding(.horizontal, 6)
                    .background(Color.orange)
                    .foregroundColor(.black)
            } else {
                Text("Observed DJ Rig data • Draft layout • Nothing sent to the S8")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            ZStack(alignment: .topLeading) {
                LayoutStudioPreviewImage(input: input).equatable()
                if section == .regions {
                    ForEach(RigPageLayout.Region.allCases, id: \.self) { region in
                        if region != .footer || current.footerModule != .hidden {
                            LayoutRegionOverlay(
                                region: region, frame: current.frame(region), tint: region == .main ? .green : .pink
                            ) { propose(region, $0) }
                        }
                    }
                    .allowsHitTesting(!model.isLocked)
                }
            }
            .frame(width: LayoutStudioMetrics.size.width, height: LayoutStudioMetrics.size.height)
            .coordinateSpace(name: LayoutStudioMetrics.coordinateSpace)
            .clipped()
            .overlay {
                if section == .regions {
                    Rectangle().strokeBorder(Color.gray).allowsHitTesting(false)
                }
            }
        }
    }

    private var input: RigPageInput {
        let base = RigLayoutDocument(name: draft.name, layout: current)
        let panel = model.shows.resolved.presenting(base).resolved(for: previewSide)
        return simulation.input(side: previewSide, page: page ?? .deck, layout: panel)
            ?? workspace.input(previewSide, decks: model.panels.readout.decks, page: page, layout: panel)
    }

    private var messages: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(allProblems.enumerated()), id: \.offset) { _, problem in
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundColor(.red)
                }
                if let feedback {
                    Text(feedback).foregroundColor(.orange)
                }
                ForEach(Array(failures.enumerated()), id: \.offset) { _, failure in
                    Label(failure, systemImage: "exclamationmark.triangle").foregroundColor(.red)
                }
                if let status {
                    Text(status).foregroundColor(.secondary)
                }
            }
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

extension LayoutStudio {
    @ViewBuilder private var controls: some View {
        if section == .shelf {
            shelf.disabled(model.isLocked)
        } else {
            LayoutStudioInspector(
                target: $target,
                draft: $draft,
                current: Binding(get: { current }, set: { current = $0 }),
                basePreviewSide: $basePreviewSide,
                page: $page,
                simulation: $simulation,
                feedback: $feedback,
                showsRegions: section == .regions,
                isLocked: model.isLocked,
                propose: propose
            )
        }
    }

    private var shelf: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Layout and theme shelf").font(.headline)
            Text("Save replaces an entry with the same name. Reuse and rollback stay in the draft until Apply.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Themes use the accent of the \(target.rawValue) layout.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if !model.shows.resolved.themes.isEmpty {
                Menu("Copy show accent") {
                    ForEach(model.shows.resolved.themes, id: \.name) { theme in
                        Button(theme.name) { current = current.withAccent(theme.panelAccent) }
                    }
                }
                Text("Use Shows → Workspace modules to apply the full theme. Live modules override draft colors.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            TextField("Layout name", text: $draft.name)
                .accessibilityLabel("Layout name")
            HStack {
                Button("Save layout") { saveLayout() }.disabled(!allProblems.isEmpty)
                Menu("Reuse layout") {
                    ForEach(library.layouts, id: \.name) { layout in
                        Button(layout.name) { stage(layout, message: "Loaded “\(layout.name)” into the draft.") }
                    }
                }
                .disabled(library.layouts.isEmpty)
            }
            Button("Restore previous layout") {
                if let previous = library.previous {
                    stage(previous, message: "Restored “\(previous.name)” into the draft. Apply to roll back.")
                }
            }
            .disabled(library.previous == nil)
            TextField("Theme name", text: $themeName)
                .accessibilityLabel("Theme name")
            HStack {
                Button("Save theme") { saveTheme() }
                Menu("Reuse theme") {
                    ForEach(library.themes, id: \.name) { theme in
                        Button(theme.name) { current = current.withAccent(theme.accent) }
                    }
                }
                .disabled(library.themes.isEmpty)
            }
            HStack {
                Button("Import…") { runImport() }
                Button("Export…") { runExport() }.disabled(!allProblems.isEmpty)
            }
        }
    }
}

extension LayoutStudio {
    private func propose(_ region: RigPageLayout.Region, _ frame: CGRect) {
        guard !model.isLocked else { return }
        if let next = current.replacing(region, with: frame) {
            current = next
            feedback = nil
        } else {
            feedback = "\(region.title) cannot overlap the \(region == .main ? "footer" : "main") region."
        }
    }

    private func apply() {
        guard !model.isLocked, allProblems.isEmpty else { return }
        if draft != workspace.layoutDocument {
            do {
                library = try store.remember(workspace.layoutDocument)
            } catch {
                report(error, action: "Could not keep the previous layout; nothing was applied")
                return
            }
            model.setLayoutDocument(draft)
        }
        dismiss()
    }

    private func stage(_ layout: RigLayoutDocument, message: String) {
        guard !model.isLocked else { return }
        draft = layout
        target = .base
        feedback = nil
        status = message
        failures = []
    }

    private func loadLibrary() {
        updateShelf(failure: "Could not open the layout and theme shelf") { try $0.load() }
    }

    private func saveLayout() {
        guard !model.isLocked else { return }
        updateShelf(success: "Saved layout “\(draft.name)”.", failure: "Layout was not saved") {
            try $0.saveLayout(draft)
        }
    }

    private func saveTheme() {
        guard !model.isLocked else { return }
        updateShelf(success: "Saved theme “\(themeName)”.", failure: "Theme was not saved") {
            try $0.saveTheme(name: themeName, accent: current.accent)
        }
    }

    private func updateShelf(
        success: String? = nil, failure: String, update: (LayoutLibraryStore) throws -> LayoutLibrary
    ) {
        do {
            library = try update(store)
            failures = []
            status = success
        } catch {
            report(error, action: failure)
        }
    }

    private func runImport() {
        guard !model.isLocked else { return }
        failures = []
        showFileOutcome(LayoutStudioFiles.importLayout { imported in
            guard !model.isLocked else { return "Performance locked; import discarded." }
            let message = "Imported “\(imported.name)” into the draft. Nothing applied."
            stage(imported, message: message)
            return message
        })
    }

    private func runExport() {
        guard !model.isLocked else { return }
        failures = allProblems
        if failures.isEmpty {
            showFileOutcome(LayoutStudioFiles.exportLayout(draft))
        }
    }

    private func showFileOutcome(_ outcome: LayoutStudioFiles.Outcome) {
        switch outcome {
        case .cancelled: break
        case let .done(message): status = message
        case let .failed(problems):
            status = nil
            failures = problems
        }
    }

    private func report(_ error: Error, action: String) {
        let problems = (error as? RigLayoutImportError)?.problems ?? [error.localizedDescription]
        showFileOutcome(.failed([action + "."] + problems))
    }
}
