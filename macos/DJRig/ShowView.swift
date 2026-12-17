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
    @State private var note = ""
    @State private var picks: [String: String] = [:]
    @State private var revisionReview: ShowRevisionReview?

    private var locked: Bool {
        preflight.locked || shows.isLocked()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                header
                if locked {
                    Text("Performance Lock is on. Preview and export still work. Unlock in Devices to change the show.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if !message.isEmpty {
                    Text(message).font(.callout)
                }
                ForEach(shows.loadIssues, id: \.self) { Text($0).font(.callout).foregroundStyle(.red) }
                stagedSection
                Divider()
                ShowCompositionView(shows: shows, locked: locked) { message = $0 }
                Divider()
                ShowModuleEditor(shows: shows, locked: locked || shows.isLocked()) { message = $0 }
                Divider()
                ShowEditor(shows: shows, workspace: workspace, locked: locked) { message = $0 }
                revisionSection
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .environment(\.showLocalLayout, workspace.layoutDocument)
        .onChange(of: shows.liveRevision) { _ in
            revisionReview = nil
            pending = nil
        }
        .onChange(of: shows.staged) { _ in
            picks = [:]
            pending = nil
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

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Show: \(shows.active.name)").font(.headline)
            Text(shows.liveSummary)
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("Import…") { chooseImport() }.disabled(locked)
                Button("Export…") { export() }
            }
        }
    }

    private var stagedSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Staged preview").font(.subheadline.weight(.semibold))
            if let staged = shows.staged {
                let preview = ShowPreview(
                    document: staged, shows: shows, unresolvedEquipment: shows.unresolvedEquipment
                )
                ShowPreviewDetails(preview: preview)
                equipmentMapping(staged)
                TextField("Revision note (optional)", text: $note).disabled(locked)
                HStack {
                    Button("Promote…") { ask(.promote(staged, baseRevision: shows.liveRevision)) }
                        .disabled(locked || !preview.canApply || shows.stagedIsOutdated)
                    Button("Discard…") { ask(.discard(staged)) }.disabled(locked)
                }
                if shows.stagedIsOutdated {
                    Text("This preview predates the live revision. Import or compose it again before promoting.")
                        .font(.callout)
                }
            } else {
                Text("Nothing staged. Compose a show, import a package or stage edits before promoting.")
                    .font(.callout).foregroundStyle(.secondary)
                DisclosureGroup("Live assignments") {
                    ShowPreviewDetails(preview: ShowPreview(document: shows.active, shows: shows))
                }
            }
        }
    }

    @ViewBuilder
    private func equipmentMapping(_ staged: ShowDocument) -> some View {
        if !shows.unresolvedEquipment.isEmpty {
            let choices = shows.knownEquipment.sorted()
            Text("Map each imported equipment slot to S8, Launchpad or DAW before promoting.")
                .font(.callout).foregroundStyle(.secondary)
            ForEach(shows.unresolvedEquipment, id: \.self) { slot in
                Picker(slot, selection: binding(for: slot)) {
                    Text("Choose…").tag("")
                    ForEach(choices, id: \.self) { Text($0).tag($0) }
                }
                .disabled(locked)
            }
            Button("Apply Mapping…") { ask(.mapEquipment(staged, picks)) }
                .disabled(locked || shows.stagedIsOutdated
                    || shows.unresolvedEquipment.contains { (picks[$0] ?? "").isEmpty })
        }
    }

    private var revisionSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Revisions").font(.subheadline.weight(.semibold))
            if shows.revisions.isEmpty {
                Text("No saved revisions yet. One is saved each time you promote or restore.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            ForEach(shows.revisions) { revision in
                HStack {
                    VStack(alignment: .leading) {
                        Text(revision.name).font(.callout)
                        Text("\(revision.date.formatted(date: .abbreviated, time: .shortened))"
                            + (revision.note.isEmpty ? "" : " · \(revision.note)"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Preview") { previewRevision(revision) }
                }
                if let review = revisionReview, review.revision.id == revision.id {
                    ShowPreviewDetails(preview: review.preview, expanded: true)
                    Button("Restore…") { ask(.restore(review)) }.disabled(locked || !review.preview.canApply)
                }
            }
        }
    }

    private func previewRevision(_ revision: ShowRevision) {
        revisionReview = nil
        do {
            let document = try shows.revisionDocument(revision.id)
            let preview = ShowPreview(document: document, shows: shows)
            revisionReview = ShowRevisionReview(revision: revision, preview: preview, liveRevision: shows.liveRevision)
            message = ""
        } catch {
            message = "Could not preview the revision: \(error.localizedDescription)"
        }
    }

    private func binding(for slot: String) -> Binding<String> {
        Binding(get: { picks[slot] ?? "" }, set: { picks[slot] = $0 })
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

    private func perform(_ action: ShowAction) {
        guard !locked else {
            message = "Locked: nothing was changed."
            return
        }
        do {
            message = try action.apply(to: shows, note: note).joined(separator: "\n")
            if case .promote = action {
                note = ""
            }
            if case .importFile = action {
                picks = [:]
            }
        } catch {
            if case .restore = action {
                revisionReview = nil
            }
            message = "Failed, nothing changed: \(error.localizedDescription)"
        }
    }
}
