import SwiftUI

/// Every change to the show asks for confirmation first and is re-checked against the lock.
struct ShowConfirmation: Identifiable {
    let id = UUID()
    let action: ShowAction

    /// Consume before invoking the write, even if it synchronously publishes more changes.
    func take(from pending: inout ShowConfirmation?) -> ShowAction? {
        guard pending?.id == id else { return nil }
        pending = nil
        return action
    }
}

enum ShowAction {
    case importFile(URL)
    case promote(ShowDocument, baseRevision: String?)
    case discard(ShowDocument)
    case restore(ShowRevisionReview)
    case mapEquipment(ShowDocument, [String: String])

    var title: String {
        switch self {
        case .importFile: "Stage this package?"
        case .promote: "Promote the staged show?"
        case .discard: "Discard the staged show?"
        case .restore: "Restore this revision?"
        case .mapEquipment: "Apply equipment mapping?"
        }
    }

    var detail: String {
        switch self {
        case let .importFile(url):
            "\(url.lastPathComponent) is validated and staged for preview. The live show does not change."
        case .promote:
            "The staged show becomes live. The current live show is saved as a revision first."
        case .discard:
            "The staged preview is removed. The live show does not change."
        case let .restore(review):
            "Revision \"\(review.revision.name)\" becomes live. The current live show is kept as a new revision."
        case .mapEquipment:
            "Imported equipment slots are mapped to the chosen local devices in the staged preview."
        }
    }
}

@MainActor
extension ShowAction {
    func apply(to shows: RigShows, note: String) throws -> [String] {
        switch self {
        case let .importFile(url):
            let report = try shows.importPackage(from: url)
            return ["Package staged. Review conflicts and map equipment, then promote."] + report.warnings
        case let .promote(staged, live):
            guard shows.liveRevision == live, shows.staged == staged else {
                throw ShowError.ioFailure("The live or staged show changed. Review the preview before promoting.")
            }
            try shows.promote(note: note)
            return ["Promoted. The previous show is saved as a revision."]
        case let .discard(staged):
            try checkStaged(staged, in: shows)
            try shows.discardStaged()
            return ["Staged preview discarded."]
        case let .restore(review):
            let current = try shows.revisionDocument(review.revision.id)
            guard current == review.preview.document, shows.liveRevision == review.liveRevision else {
                throw ShowError.ioFailure("The revision or live show changed. Preview it again before restoring.")
            }
            try shows.restore(revision: review.revision.id)
            return ["Restored \"\(review.revision.name)\"."]
        case let .mapEquipment(staged, choices):
            try checkStaged(staged, in: shows)
            try shows.resolveEquipment(choices)
            return ["Equipment mapped."]
        }
    }

    private func checkStaged(_ staged: ShowDocument, in shows: RigShows) throws {
        guard shows.staged == staged else {
            throw ShowError.ioFailure("The staged show changed. Review it again before continuing.")
        }
    }
}

struct ShowRevisionReview {
    let revision: ShowRevision
    let preview: ShowPreview
    let liveRevision: String?
}

@MainActor
struct ShowView: View {
    @ObservedObject var shows: RigShows
    @ObservedObject var preflight: RigPreflightMonitor
    @ObservedObject var workspace: RigWorkspace

    @State private var pending: ShowConfirmation?
    @State private var message = ""
    @State private var compositionMessage = ""
    @State private var modulesMessage = ""
    @State private var editsMessage = ""
    @State private var revisionMessage = ""
    @State private var note = ""
    @State private var picks: [String: String] = [:]
    @State private var stagedDraftBase: RigShows.DraftBase?
    @State private var revisionReview: ShowRevisionReview?

    private var dirty: Bool {
        !note.isEmpty || !picks.isEmpty
    }

    private var stale: Bool {
        dirty && stagedDraftBase != shows.draftBase
    }

    private var locked: Bool {
        preflight.locked || shows.isLocked()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            liveSection
            if locked {
                Label("Preview and export are available. Use Unlock… at the top of Setup to make changes.",
                      systemImage: "lock.fill")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            feedback(message)
            ForEach(shows.loadIssues, id: \.self) { Text($0).font(.callout).foregroundStyle(.red) }
            stagedSection
            editingSections
            revisionSection
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.showLocalLayout, workspace.layoutDocument)
        .onChange(of: shows.liveRevision) { _ in
            revisionReview = nil
            pending = nil
        }
        .preference(key: RigDraftKey.self, value: dirty ? "staged show details" : "")
        .onChange(of: shows.draftBase) { current in
            if !dirty {
                stagedDraftBase = current
            }
            pending = nil
        }
        .onAppear {
            if stagedDraftBase == nil {
                stagedDraftBase = shows.draftBase
            }
        }
        .onChange(of: locked) {
            if $0 {
                pending = nil
            }
        }
        .sheet(item: $pending) { request in
            VStack(alignment: .leading, spacing: 12) {
                Text(request.action.title).font(.headline)
                Text(request.action.detail).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button("Cancel") { _ = request.take(from: &pending) }
                        .keyboardShortcut(.cancelAction)
                    Button("Confirm") {
                        if let action = request.take(from: &pending) {
                            perform(action)
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
            .frame(width: 380)
        }
    }

    private func ask(_ action: ShowAction) {
        pending = ShowConfirmation(action: action)
    }
}

extension ShowView {
    private var liveSection: some View {
        RigSection {
            HStack(spacing: 8) {
                RigStatus("Live show", color: .green)
                Spacer()
                Button("Export Live Show…", action: export)
                Button("Import Package…", action: chooseImport)
                    .disabled(locked)
            }
            RigHeading(shows.active.name, systemImage: "music.note.list")
            Text(shows.liveSummary)
                .font(.callout)
                .foregroundStyle(.secondary)
            if shows.staged == nil {
                DisclosureGroup("Live assignments") {
                    ShowPreviewDetails(preview: ShowPreview(document: shows.active, shows: shows))
                }
            }
        }
    }

    private var stagedSection: some View {
        RigSection("Staged show", systemImage: "doc.badge.clock") {
            if stale {
                ShowDraftConflict(reload: resetStagedDraft)
            }
            if let staged = shows.staged {
                let preview = ShowPreview(
                    document: staged, shows: shows, unresolvedEquipment: shows.unresolvedEquipment
                )
                Text(staged.name).font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 8) {
                    TextField("Revision note (optional)", text: $note)
                        .disabled(locked || stale)
                    Spacer(minLength: 4)
                    Button("Discard…", role: .destructive) { ask(.discard(staged)) }
                        .disabled(locked)
                    Button("Promote to Live…") { ask(.promote(staged, baseRevision: shows.liveRevision)) }
                        .buttonStyle(.borderedProminent)
                        .disabled(locked || stale || !preview.canApply || shows.stagedIsOutdated)
                }
                if shows.stagedIsOutdated {
                    Label("This preview predates the live revision. Import or compose it again before promoting.",
                          systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
                ShowPreviewDetails(preview: preview, showsName: false)
                equipmentMapping(staged)
            } else {
                Text("Nothing staged. Import a package, compose a show or stage edits below.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var editingSections: some View {
        VStack(alignment: .leading, spacing: 8) {
            RigSection {
                ShowCompositionView(shows: shows, locked: locked) { compositionMessage = $0 }
                feedback(compositionMessage)
            }
            RigSection {
                ShowModuleEditor(shows: shows, locked: locked) { modulesMessage = $0 }
                feedback(modulesMessage)
                Divider()
                ShowEditor(shows: shows, workspace: workspace, locked: locked) { editsMessage = $0 }
                feedback(editsMessage)
            }
        }
    }

    @ViewBuilder
    private func feedback(_ text: String) -> some View {
        if !text.isEmpty {
            Text(text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func equipmentMapping(_ staged: ShowDocument) -> some View {
        if !shows.unresolvedEquipment.isEmpty {
            let choices = shows.knownEquipment.sorted()
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Text("Map imported equipment").font(.headline)
                Text("Choose an S8, Launchpad or DAW for each slot before promoting.")
                    .font(.callout).foregroundStyle(.secondary)
                ForEach(shows.unresolvedEquipment, id: \.self) { slot in
                    Picker(slot, selection: binding(for: slot)) {
                        Text("Choose…").tag("")
                        ForEach(choices, id: \.self) { Text($0).tag($0) }
                    }
                    .disabled(locked || stale)
                }
                Button("Apply Mapping…") { ask(.mapEquipment(staged, picks)) }
                    .disabled(locked || stale || shows.stagedIsOutdated
                        || shows.unresolvedEquipment.contains { (picks[$0] ?? "").isEmpty })
            }
        }
    }

    private var revisionSection: some View {
        RigSection {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 8) {
                    feedback(revisionMessage)
                    if shows.revisions.isEmpty {
                        Text("No saved revisions yet. One is saved each time you promote or restore.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    ForEach(shows.revisions) { revision in
                        ShowRevisionRow(
                            revision: revision,
                            review: revisionReview?.revision.id == revision.id ? revisionReview : nil,
                            locked: locked,
                            preview: { previewRevision(revision) },
                            restore: { ask(.restore($0)) }
                        )
                    }
                }
                .padding(.top, 6)
            } label: {
                Label("Revision history (\(shows.revisions.count))", systemImage: "clock.arrow.circlepath")
                    .font(.headline)
            }
        }
    }

    private func previewRevision(_ revision: ShowRevision) {
        revisionReview = nil
        do {
            let document = try shows.revisionDocument(revision.id)
            let preview = ShowPreview(document: document, shows: shows)
            revisionReview = ShowRevisionReview(revision: revision, preview: preview, liveRevision: shows.liveRevision)
            revisionMessage = ""
        } catch {
            revisionMessage = "Could not preview the revision: \(error.localizedDescription)"
        }
    }

    private func binding(for slot: String) -> Binding<String> {
        Binding(get: { picks[slot] ?? "" }, set: { picks[slot] = $0.isEmpty ? nil : $0 })
    }

    private func chooseImport() {
        guard !locked, let url = ShowFiles.chooseImport() else { return }
        ask(.importFile(url))
    }

    private func export() {
        guard let url = ShowFiles.chooseExport(suggestedName: shows.active.name) else { return }
        do {
            try shows.exportPackage(to: url)
            message = "Exported to \(url.lastPathComponent)."
        } catch {
            message = "Export failed: \(error.localizedDescription)"
        }
    }

    private func resetStagedDraft() {
        note = ""
        picks = [:]
        stagedDraftBase = shows.draftBase
    }

    private func perform(_ action: ShowAction) {
        guard !locked else {
            message = "Locked: nothing was changed."
            return
        }
        do {
            switch action {
            case .promote, .mapEquipment:
                if let stagedDraftBase, dirty {
                    try shows.checkDraftBase(stagedDraftBase)
                }
            default:
                break
            }
            let result = try action.apply(to: shows, note: note).joined(separator: "\n")
            if case .restore = action {
                revisionMessage = result
            } else {
                message = result
            }
            switch action {
            case .promote:
                resetStagedDraft()
            case .mapEquipment:
                picks = [:]
                stagedDraftBase = shows.draftBase
            default:
                break
            }
        } catch {
            let failure = "Failed, nothing changed: \(error.localizedDescription)"
            if case .restore = action {
                revisionReview = nil
                revisionMessage = failure
            } else {
                message = failure
            }
        }
    }
}
