import SwiftUI

/// Every change to the show asks for confirmation first and is re-checked against the lock.
private enum ShowAction: Identifiable {
    case importFile(URL)
    case promote(ShowDocument, replacing: ShowDocument)
    case discard(ShowDocument)
    case restore(ShowRevisionReview)
    case mapEquipment(ShowDocument, [String: String])

    var id: String {
        switch self {
        case let .importFile(url): "import:\(url.path)"
        case .promote: "promote"
        case .discard: "discard"
        case let .restore(review): "restore:\(review.revision.id)"
        case .mapEquipment: "map"
        }
    }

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

private struct ShowRevisionReview {
    let revision: ShowRevision
    let preview: ShowPreview
    let live: ShowDocument
}

@MainActor
struct ShowView: View {
    @ObservedObject var shows: RigShows
    @ObservedObject var preflight: RigPreflightMonitor
    @ObservedObject var workspace: RigWorkspace

    @State private var pending: ShowAction?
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
        .onChange(of: shows.active) { _ in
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
        .alert(item: $pending) { action in
            Alert(
                title: Text(action.title),
                message: Text(action.detail),
                primaryButton: .default(Text("Confirm")) { perform(action) },
                secondaryButton: .cancel()
            )
        }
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
                    Button("Promote…") { pending = .promote(staged, replacing: shows.active) }
                        .disabled(locked || !preview.canApply)
                    Button("Discard…") { pending = .discard(staged) }.disabled(locked)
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
            Button("Apply Mapping…") { pending = .mapEquipment(staged, picks) }
                .disabled(locked || shows.unresolvedEquipment.contains { (picks[$0] ?? "").isEmpty })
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
                    Button("Restore…") { pending = .restore(review) }.disabled(locked || !review.preview.canApply)
                }
            }
        }
    }

    private func previewRevision(_ revision: ShowRevision) {
        revisionReview = nil
        do {
            let document = try shows.revisionDocument(revision.id)
            let preview = ShowPreview(document: document, shows: shows)
            revisionReview = ShowRevisionReview(revision: revision, preview: preview, live: shows.active)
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
        pending = .importFile(url)
    }

    private func export() {
        guard let url = ShowFiles.chooseExport(suggestedName: shows.active.name) else { return }
        run("Exported to \(url.lastPathComponent).") {
            try shows.exportPackage(to: url)
            return []
        }
    }

    private func perform(_ action: ShowAction) {
        guard !locked else {
            message = "Locked: nothing was changed."
            return
        }
        switch action {
        case let .importFile(url):
            run("Package staged. Review conflicts and map equipment, then promote.") {
                let report = try shows.importPackage(from: url)
                picks = [:]
                return report.warnings
            }
        case let .promote(staged, live):
            guard shows.active == live, stagedIsCurrent(staged) else {
                message = "The live or staged show changed. Review the staged preview before promoting."
                return
            }
            run("Promoted. The previous show is saved as a revision.") {
                try shows.promote(note: note)
                note = ""
                return []
            }
        case let .discard(staged):
            guard stagedIsCurrent(staged) else { return }
            run("Staged preview discarded.") {
                try shows.discardStaged()
                return []
            }
        case let .restore(review):
            restore(review)
        case let .mapEquipment(staged, choices):
            guard stagedIsCurrent(staged) else { return }
            run("Equipment mapped.") {
                try shows.resolveEquipment(choices)
                return []
            }
        }
    }

    private func stagedIsCurrent(_ staged: ShowDocument) -> Bool {
        guard shows.staged == staged else {
            message = "The staged show changed. Review it again before continuing."
            return false
        }
        return true
    }

    private func restore(_ review: ShowRevisionReview) {
        run("Restored \"\(review.revision.name)\".") {
            let current = try shows.revisionDocument(review.revision.id)
            guard current == review.preview.document, shows.active == review.live else {
                revisionReview = nil
                throw ShowError.ioFailure("The revision or live show changed. Preview it again before restoring.")
            }
            try shows.restore(revision: review.revision.id)
            return []
        }
    }

    private func run(_ success: String, _ work: () throws -> [String]) {
        do {
            message = try ([success] + work()).joined(separator: "\n")
        } catch {
            message = "Failed, nothing changed: \(error.localizedDescription)"
        }
    }
}
