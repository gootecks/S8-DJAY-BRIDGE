import SwiftUI

/// Every change to the show asks for confirmation first and is re-checked against the lock.
private enum ShowAction: Identifiable {
    case importFile(URL)
    case promote
    case discard
    case restore(ShowRevision)
    case mapEquipment

    var id: String {
        switch self {
        case let .importFile(url): "import:\(url.path)"
        case .promote: "promote"
        case .discard: "discard"
        case let .restore(revision): "restore:\(revision.id)"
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
        case let .restore(revision):
            "Revision \"\(revision.name)\" becomes live. The current live show is kept as a new revision."
        case .mapEquipment:
            "Imported equipment slots are mapped to the chosen local devices in the staged preview."
        }
    }
}

@MainActor
struct ShowView: View {
    @ObservedObject var shows: RigShows
    @ObservedObject var preflight: RigPreflightMonitor
    let workspace: RigWorkspace

    @State private var pending: ShowAction?
    @State private var message = ""
    @State private var note = ""
    @State private var picks: [String: String] = [:]

    private var locked: Bool {
        preflight.locked || shows.isLocked()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                header
                if locked {
                    Text("Performance Lock is on. Staging, promotion, restore and import are disabled; "
                        + "export still works. Unlock in Devices to change the show.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if !message.isEmpty {
                    Text(message).font(.callout)
                }
                ForEach(shows.loadIssues, id: \.self) { Text($0).font(.callout).foregroundStyle(.red) }
                stagedSection
                previewSection
                ShowEditor(shows: shows, workspace: workspace, locked: locked) { message = $0 }
                revisionSection
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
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
            Text("Profile \(shows.active.profile) · Workspace \(shows.active.workspace) · "
                + "\(shows.active.bindings.count) controls · \(shows.active.macros.count) macros")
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
                Text("\(staged.name): \(staged.bindings.count) controls, \(staged.macros.count) macros")
                    .font(.callout)
                equipmentMapping
                TextField("Revision note (optional)", text: $note)
                HStack {
                    Button("Promote…") { pending = .promote }
                        .disabled(locked || !shows.unresolvedEquipment.isEmpty)
                    Button("Discard…") { pending = .discard }.disabled(locked)
                }
            } else {
                Text("Nothing staged. Import a package or stage edits to preview before promoting.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var equipmentMapping: some View {
        if !shows.unresolvedEquipment.isEmpty {
            let choices = shows.knownEquipment.sorted()
            Text("Map each imported equipment slot to S8, Launchpad or DAW before promoting.")
                .font(.callout).foregroundStyle(.secondary)
            ForEach(shows.unresolvedEquipment, id: \.self) { slot in
                Picker(slot, selection: binding(for: slot)) {
                    Text("Choose…").tag("")
                    ForEach(choices, id: \.self) { Text($0).tag($0) }
                }
            }
            Button("Apply Mapping…") { pending = .mapEquipment }
                .disabled(locked || shows.unresolvedEquipment.contains { (picks[$0] ?? "").isEmpty })
        }
    }

    private var previewSection: some View {
        let conflicts = shows.conflicts
        let lines = shows.previewSummary
        return VStack(alignment: .leading, spacing: 4) {
            Text("Effective assignments (\(shows.staged == nil ? "live" : "staged"))")
                .font(.subheadline.weight(.semibold))
            if conflicts.isEmpty {
                Text("No conflicts.").font(.callout).foregroundStyle(.secondary)
            } else {
                Text("Conflicts (\(conflicts.count))").font(.callout.weight(.semibold))
                ForEach(conflicts, id: \.self) { Text($0).font(.callout).foregroundStyle(.orange) }
            }
            DisclosureGroup("Assignments (\(lines.count))") {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text(line).font(.callout.monospaced())
                    }
                }
            }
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
                    Button("Restore…") { pending = .restore(revision) }.disabled(locked)
                }
            }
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
        case .promote:
            run("Promoted. The previous show is saved as a revision.") {
                try shows.promote(note: note)
                note = ""
                return []
            }
        case .discard:
            run("Staged preview discarded.") {
                try shows.discardStaged()
                return []
            }
        case let .restore(revision):
            run("Restored \"\(revision.name)\".") {
                try shows.restore(revision: revision.id)
                return []
            }
        case .mapEquipment:
            run("Equipment mapped.") {
                try shows.resolveEquipment(picks)
                return []
            }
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
