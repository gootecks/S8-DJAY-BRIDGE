import Foundation
import S8Views

/// Live and staged show configuration. `active` is what performs; `staged` is a preview that only
/// `promote()` can make live. Importing, staging and restoring never apply anything by themselves.
@MainActor
final class RigShows: ObservableObject {
    @Published private(set) var active: ShowDocument {
        didSet { resolved = active.effective }
    }

    /// `active` with inheritance applied. Recomputed only when `active` changes; runtime uses this.
    private(set) var resolved: ShowDocument

    var liveSummary: String {
        "Profile \(resolved.profile) · Workspace \(resolved.workspace) · "
            + "\(resolved.bindings.count) controls · \(resolved.macros.count) macros"
    }

    @Published private(set) var staged: ShowDocument?
    private var stagedBase: String?
    @Published private(set) var liveRevision: String?

    var stagedIsOutdated: Bool {
        staged != nil && stagedBase != liveRevision
    }

    @Published private(set) var unresolvedEquipment: [String] = []
    @Published private(set) var revisions: [ShowRevision] = []
    @Published private(set) var loadIssues: [String] = []

    /// Set by the app; true while Performance Lock is on.
    var isLocked: () -> Bool = { false }
    /// Logical equipment roles package slots can be mapped onto.
    var knownEquipment: Set<String> = ShowDocument.builtInRoles
    /// Called after a successful live write, with the outgoing snapshot and optionally the restored revision.
    /// The current live revision and the history being restored are still available at this point.
    var onSaveRevision: ((_ snapshot: String, _ restored: String?) -> Void)?
    /// Called with the resolved live show after it changes. Never called for staging.
    var onPromote: ((ShowDocument) -> Void)?

    private let store: ShowArchiveStore
    private let now: () -> Date

    init(store: ShowArchiveStore = .standard, now: @escaping () -> Date = Date.init) {
        self.store = store
        self.now = now
        liveRevision = store.latestRevisionID
        var issues: [String] = []
        var live = ShowDocument()
        do {
            if let stored = try store.loadLive() {
                live = stored
            }
        } catch {
            issues.append("Live show not loaded (\(error.localizedDescription)). Restore a revision to recover.")
        }
        active = live
        resolved = live.effective
        do {
            if let pending = try store.loadStaged() {
                staged = pending.document
                stagedBase = pending.baseRevision
                let open = Set(pending.unresolved)
                    .union(ShowArchive.openSlots(pending.document, known: knownEquipment))
                unresolvedEquipment = open.sorted()
            }
        } catch {
            issues.append("Staged show discarded: \(error.localizedDescription)")
        }
        loadIssues = issues
        revisions = store.revisions()
    }

    // MARK: Preview

    var conflicts: [String] {
        conflicts(of: staged ?? active)
    }

    var previewSummary: [String] {
        previewSummary(of: staged ?? active)
    }

    func conflicts(of document: ShowDocument) -> [String] {
        document.conflictLines()
    }

    func previewSummary(of document: ShowDocument) -> [String] {
        document.previewLines()
    }

    // MARK: Layers

    private var layers: ShowLayerStore {
        ShowLayerStore(directory: store.directory)
    }

    func layerNames(_ kind: ShowLayerKind) throws -> [String] {
        try layers.names(kind)
    }

    func saveLayer(_ kind: ShowLayerKind, name: String) throws {
        try guardUnlocked()
        try layers.save(kind, name: name, document: staged ?? active)
    }

    func composition(_ choices: [ShowLayerKind: String], name: String) throws -> ShowDocument {
        try layers.compose(choices, name: name)
    }

    func stageComposition(_ document: ShowDocument, editingPreview: Bool = false) throws {
        try guardUnlocked()
        let result = try ShowArchive.resolve(document, equipment: [:], known: knownEquipment)
        guard result.unresolved.isEmpty else { throw ShowError.unresolvedEquipment(result.unresolved) }
        try put(result.document, unresolved: [], base: editingPreview ? editBase : liveRevision)
    }

    // MARK: Staging

    struct DraftBase: Equatable {
        let liveRevision: String?
        let active: ShowDocument
        let staged: ShowDocument?
        let stagedBase: String?
        let unresolvedEquipment: [String]

        var document: ShowDocument {
            staged ?? active
        }
    }

    var draftBase: DraftBase {
        DraftBase(
            liveRevision: liveRevision, active: active, staged: staged, stagedBase: staged == nil ? nil : stagedBase,
            unresolvedEquipment: unresolvedEquipment
        )
    }

    func checkDraftBase(_ expected: DraftBase) throws {
        guard draftBase == expected else {
            throw ShowError.ioFailure("The live or staged show changed. Review the current show before staging.")
        }
    }

    private func guardUnlocked() throws {
        if isLocked() {
            throw ShowError.locked
        }
    }

    /// A draft made before the first revision has a meaningful nil base.
    private var editBase: String? {
        staged == nil ? liveRevision : stagedBase
    }

    private func put(_ document: ShowDocument, unresolved: [String], base: String?) throws {
        try store.saveStaged(document, unresolved: unresolved, baseRevision: base)
        stagedBase = base
        staged = document
        unresolvedEquipment = unresolved
    }

    func stage(
        bindings: [RigBinding], macros: [RigMacro], layout: RigLayoutDocument?, from base: DraftBase? = nil
    ) throws {
        try guardUnlocked()
        if let base {
            try checkDraftBase(base)
        }
        var next = staged ?? active
        next.bindings = bindings
        next.macros = macros
        next.layout = layout
        try put(next, unresolved: staged == nil ? [] : unresolvedEquipment, base: editBase)
    }

    func discardStaged() throws {
        try guardUnlocked()
        try store.removeStaged()
        staged = nil
        unresolvedEquipment = []
    }

    func resolveEquipment(_ map: [String: String]) throws {
        try guardUnlocked()
        guard let staged else { throw ShowError.noStaged }
        let result = try ShowArchive.resolve(staged, equipment: map, known: knownEquipment)
        try put(result.document, unresolved: result.unresolved, base: stagedBase)
    }

    // MARK: Promotion and revisions

    /// Makes the staged show live only after validation and saving a revision of the previous live show.
    func promote(note: String = "") throws {
        try guardUnlocked()
        guard let next = staged else { throw ShowError.noStaged }
        guard !stagedIsOutdated else {
            throw ShowError.ioFailure("The live show changed. Stage the preview again before promoting.")
        }
        let revisionNote = note.isEmpty ? "Before promoting \(next.name)" : note
        try install(next, before: revisionNote, unresolved: unresolvedEquipment)
        do {
            try store.removeStaged()
            staged = nil
            unresolvedEquipment = []
        } catch {
            loadIssues.append("Promoted, but could not clear the staged show: \(error.localizedDescription)")
        }
    }

    func revisionDocument(_ id: String) throws -> ShowDocument {
        try store.document(revision: id).1
    }

    func restore(revision id: String) throws {
        try guardUnlocked()
        let document = try revisionDocument(id)
        try install(document, before: "Before restoring revision \(id)", restoring: id)
    }

    private func install(
        _ document: ShowDocument, before note: String, unresolved: [String] = [], restoring: String? = nil
    ) throws {
        let found = document.problems()
        guard found.isEmpty else { throw ShowError.invalid(found) }
        let open = Set(unresolved).union(ShowArchive.openSlots(document, known: knownEquipment)).sorted()
        guard open.isEmpty else { throw ShowError.unresolvedEquipment(open) }
        guard store.latestRevisionID == liveRevision else {
            throw ShowError.ioFailure("The live show changed on disk. Reopen DJ Rig before continuing.")
        }
        let saved = try store.saveRevision(active, note: note, date: now())
        do {
            try store.saveLive(document)
        } catch {
            store.deleteRevision(saved.id)
            throw error
        }
        onSaveRevision?(saved.id, restoring)
        store.pruneRevisions()
        liveRevision = saved.id
        active = document
        revisions = store.revisions()
        onPromote?(resolved)
    }

    // MARK: Import and export

    func packageData(of document: ShowDocument) throws -> Data {
        try ShowArchive.encode(document)
    }

    /// Exports the live show. Read-only, so it is allowed while locked.
    func exportPackage(to url: URL) throws {
        let data = try packageData(of: active)
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            throw ShowError.ioFailure("Could not write the package: \(error.localizedDescription)")
        }
    }

    func importPackage(from url: URL, equipment: [String: String] = [:]) throws -> ShowImportReport {
        try guardUnlocked()
        return try importPackage(data: ShowArchive.read(url), equipment: equipment)
    }

    /// Validates and stages a package. Live state is untouched; promotion stays explicit.
    func importPackage(data: Data, equipment: [String: String] = [:]) throws -> ShowImportReport {
        try guardUnlocked()
        let parsed = try ShowArchive.decode(data)
        let result = try ShowArchive.resolve(parsed, equipment: equipment, known: knownEquipment)
        var warnings = conflicts(of: result.document)
        if !result.unresolved.isEmpty {
            warnings.append("Equipment not yet mapped: \(result.unresolved.joined(separator: ", ")).")
        }
        try put(result.document, unresolved: result.unresolved, base: liveRevision)
        return ShowImportReport(
            document: result.document, unresolvedEquipment: result.unresolved, warnings: warnings
        )
    }
}
