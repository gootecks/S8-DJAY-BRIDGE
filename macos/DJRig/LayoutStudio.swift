import S8Views
import SwiftUI

/// Workspace for editing a rig layout document: the base layout and the optional left and right overrides.
/// Preview, imports and library operations edit a draft; only Apply changes the performing layout.
@MainActor
struct LayoutStudio: View {
    @ObservedObject var model: RigModel
    @ObservedObject var workspace: RigWorkspace
    private let libraryStore: LayoutLibraryStore?
    var close: () -> Void = {}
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
        case page = "Page", regions = "Regions", library = "Library"
    }

    init(
        model: RigModel, workspace: RigWorkspace, libraryStore: LayoutLibraryStore? = nil,
        initialSimulation: LayoutPreviewSimulation = .none, close: @escaping () -> Void = {}
    ) {
        self.model = model
        self.workspace = workspace
        self.libraryStore = libraryStore
        self.close = close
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

    private var dirty: Bool {
        draft != workspace.layoutDocument
    }

    private var allProblems: [String] {
        draft.problems()
    }

    private var store: LayoutLibraryStore {
        get throws { try libraryStore ?? .local() }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            RigHeading("Layout Studio", systemImage: "rectangle.on.rectangle")
            HStack(alignment: .top, spacing: 12) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        previewHeader
                        preview
                        previewControls
                        messages
                    }
                    .frame(maxWidth: LayoutStudioMetrics.size.width)
                    .frame(maxWidth: .infinity)
                }
                Divider()
                inspector
                    .frame(minWidth: 276, idealWidth: 310, maxWidth: 310)
            }
            Divider()
            footer
        }
        .padding(16)
        .preference(key: RigDraftKey.self, value: dirty ? "Layout Studio draft" : "")
        .onAppear(perform: loadLibrary)
    }

    private var inspector: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Inspector section", selection: $section) {
                ForEach(Section.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            HStack(spacing: 10) {
                Text("Edit").font(.callout)
                Picker("Layout target", selection: $target) {
                    ForEach(Target.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .help("Edit the base layout or an individual panel override")
            }
            ScrollView {
                controls.padding(.trailing, 8)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if model.isLocked {
                Label("Performance locked. Layout changes are paused.", systemImage: "lock.fill")
                    .font(.callout)
            } else {
                Text("The preview does not send changes to the S8.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if dirty {
                Button("Cancel", action: close)
                    .operatorTarget("studio.cancel")
                Button("Apply", action: apply)
                    .disabled(model.isLocked || !allProblems.isEmpty)
            } else {
                Button("Done", action: close)
            }
        }
    }

    private var previewHeader: some View {
        HStack(spacing: 10) {
            Text("Panel Preview").font(.headline).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Picker("Preview data", selection: $simulation) {
                ForEach(LayoutPreviewSimulation.allCases) { Text($0.rawValue).tag($0) }
            }
            .labelsHidden()
        }
    }

    private var previewControls: some View {
        HStack(spacing: 16) {
            Picker("Page", selection: $page) {
                Text(simulation.isSimulated ? "Default (Deck)" : "Current panel page").tag(nil as RigPage?)
                ForEach(RigPage.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
            }
            .accessibilityLabel("Preview page")
            Spacer(minLength: 0)
            if target == .base {
                Picker("Side", selection: $basePreviewSide) {
                    Text("Left").tag(PanelSide.left)
                    Text("Right").tag(PanelSide.right)
                }
                .pickerStyle(.segmented)
                .fixedSize()
                .accessibilityLabel("Preview side")
            } else {
                Text("\(target.rawValue) panel").foregroundStyle(.secondary)
            }
        }
    }

    private var preview: some View {
        GeometryReader { geometry in
            let scale = geometry.size.width / LayoutStudioMetrics.size.width
            ZStack(alignment: .topLeading) {
                LayoutStudioPreviewImage(input: input).equatable()
                if section == .regions {
                    ForEach(RigPageLayout.Region.allCases, id: \.self) { region in
                        if region != .footer || current.footerModule != .hidden {
                            LayoutRegionOverlay(
                                region: region, frame: current.frame(region), tint: region == .main ? .green : .pink,
                                scale: scale
                            ) { propose(region, $0) }
                        }
                    }
                    .allowsHitTesting(!model.isLocked)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .coordinateSpace(name: LayoutStudioMetrics.coordinateSpace)
            .clipped()
            .overlay {
                if section == .regions {
                    Rectangle().strokeBorder(Color.gray).allowsHitTesting(false)
                }
            }
        }
        .aspectRatio(LayoutStudioMetrics.size, contentMode: .fit)
    }

    private var input: RigPageInput {
        let base = RigLayoutDocument(name: draft.name, layout: current)
        let panel = model.shows.resolved.presenting(base).resolved(for: previewSide)
        return simulation.input(side: previewSide, page: page ?? .deck, layout: panel)
            ?? workspace.input(previewSide, decks: model.panels.readout.decks, page: page, layout: panel)
    }

    private var messages: some View {
        VStack(alignment: .leading, spacing: 4) {
            if simulation.isSimulated {
                RigStatus("Simulated data", color: .orange)
            }
            ForEach(Array(allProblems.enumerated()), id: \.offset) { _, problem in
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
            if let feedback {
                Label(feedback, systemImage: "exclamationmark.circle").foregroundStyle(.orange)
            }
            ForEach(Array(failures.enumerated()), id: \.offset) { _, failure in
                Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
            if let status {
                Text(status).foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension LayoutStudio {
    @ViewBuilder private var controls: some View {
        if section == .library {
            LayoutStudioLibrary(
                name: $draft.name, themeName: $themeName, library: library, showThemes: model.shows.resolved.themes,
                target: target, isValid: allProblems.isEmpty, stage: stage, saveLayout: saveLayout,
                saveTheme: saveTheme, useAccent: { current = current.withAccent($0) },
                importLayout: runImport, exportLayout: runExport
            )
            .disabled(model.isLocked)
        } else {
            LayoutStudioInspector(
                target: target,
                draft: $draft,
                current: Binding(get: { current }, set: { current = $0 }),
                feedback: $feedback,
                showsRegions: section == .regions,
                isLocked: model.isLocked,
                propose: propose
            )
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
        guard dirty, !model.isLocked, allProblems.isEmpty else { return }
        do {
            library = try store.remember(workspace.layoutDocument)
        } catch {
            report(error, action: "Could not keep the previous layout; nothing was applied")
            return
        }
        model.setLayoutDocument(draft)
        failures = []
        status = "Applied “\(draft.name)”."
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
        updateLibrary(failure: "Could not open the layout library") { try $0.load() }
    }

    private func saveLayout() {
        guard !model.isLocked else { return }
        updateLibrary(success: "Saved layout “\(draft.name)”.", failure: "Layout was not saved") {
            try $0.saveLayout(draft)
        }
    }

    private func saveTheme() {
        guard !model.isLocked else { return }
        updateLibrary(success: "Saved theme “\(themeName)”.", failure: "Theme was not saved") {
            try $0.saveTheme(name: themeName, accent: current.accent)
        }
    }

    private func updateLibrary(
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
