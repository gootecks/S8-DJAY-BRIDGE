import Combine
import Foundation

/// State and actions behind the assignment editor. Edits stay in `pending` until staged;
/// staging only sets a preview in `RigShows`, promotion belongs to the show screen.
@MainActor
final class AssignmentModel: ObservableObject {
    let controls: RigControls
    let shows: RigShows
    let preflight: RigPreflightMonitor
    let workspace: RigWorkspace

    @Published private(set) var pending: [RigBinding]
    @Published var draft: AssignmentDraft?
    @Published private(set) var message: String?
    @Published private(set) var staged = false
    private var base: [RigBinding]
    private var cancellables = Set<AnyCancellable>()

    init(controls: RigControls, shows: RigShows, preflight: RigPreflightMonitor, workspace: RigWorkspace) {
        self.controls = controls
        self.shows = shows
        self.preflight = preflight
        self.workspace = workspace
        let start = shows.staged ?? shows.active
        base = start.bindings
        pending = start.bindings
        // @Published emits before it stores, so hop a run-loop turn to read the new show.
        shows.$active.dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.showChanged() }.store(in: &cancellables)
        shows.$staged.dropFirst().receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.showChanged() }.store(in: &cancellables)
    }

    /// The preview being edited: a staged show when one exists, otherwise the live one.
    var current: ShowDocument {
        shows.staged ?? shows.active
    }

    var isLocked: Bool {
        preflight.locked || shows.isLocked()
    }

    var dirty: Bool {
        pending != base
    }

    var conflicts: Set<String> {
        AssignmentEdit.conflicts(in: pending)
    }

    /// The active show changed underneath us. Unsaved edits are kept; a clean editor follows it.
    private func showChanged() {
        guard current.bindings != base else { return }
        guard !dirty else {
            message = "The show changed. Your unstaged edits are kept."
            return
        }
        base = current.bindings
        pending = base
        staged = false
    }

    func add() {
        guard guardUnlocked() else { return }
        controls.cancelLearn()
        draft = AssignmentDraft()
        message = nil
    }

    func edit(_ binding: RigBinding) {
        guard guardUnlocked() else { return }
        controls.cancelLearn()
        draft = AssignmentDraft(binding)
        message = nil
    }

    /// Starts Learn. The next physical or external control fills the draft, or opens a new one.
    func learn() {
        guard guardUnlocked() else { return }
        message = "Press a control on the S8 or the selected MIDI input."
        controls.beginLearn { [weak self] control in self?.captured(control) }
    }

    func cancelLearn() {
        controls.cancelLearn()
        message = nil
    }

    private func captured(_ control: String) {
        guard !isLocked else { return }
        var next = draft ?? AssignmentDraft()
        next.control = control
        if next.scope == .page, next.match.isEmpty {
            next.match = AssignmentCatalog.currentPage(of: control, workspace: workspace)
        }
        if next.id == nil, let existing = pending.first(where: { $0.control == control }) {
            message = "\(AssignmentCatalog.label(control)) is already assigned. Editing that assignment."
            next = AssignmentDraft(existing)
        } else {
            message = "Learned \(AssignmentCatalog.label(control))."
        }
        draft = next
    }

    func setScope(_ scope: RigScope) {
        guard var next = draft else { return }
        next.scope = scope
        switch scope {
        case .device: next.match = "*"
        case .profile: next.match = current.profile
        case .workspace: next.match = current.workspace
        case .page: next.match = AssignmentCatalog.currentPage(of: next.control, workspace: workspace)
        case .modifier: next.match = ""
        }
        draft = next
    }

    func saveDraft() {
        guard let current = draft else { return }
        do {
            pending = try AssignmentEdit.commit(current, into: pending, locked: isLocked)
            controls.cancelLearn()
            draft = nil
            staged = false
            message = "Assignment kept. Stage the changes to preview them."
        } catch {
            message = error.localizedDescription
        }
    }

    func cancelDraft() {
        controls.cancelLearn()
        draft = nil
        message = nil
    }

    func remove(_ binding: RigBinding) {
        do {
            pending = try AssignmentEdit.remove(id: binding.id, from: pending, locked: isLocked)
            if draft?.id == binding.id {
                draft = nil
            }
            staged = false
            message = "Removed \(AssignmentCatalog.label(binding.control))."
        } catch {
            message = error.localizedDescription
        }
    }

    /// Discards every unstaged edit.
    func revert() {
        controls.cancelLearn()
        pending = base
        draft = nil
        staged = false
        message = nil
    }

    /// Previews the edited list with the active macros and layout untouched. Never promotes.
    func stage() {
        guard guardUnlocked() else { return }
        do {
            let source = current
            try shows.stage(
                bindings: pending, macros: source.macros, layout: source.layout ?? workspace.layoutDocument
            )
            base = pending
            controls.cancelLearn()
            staged = true
            message = "Staged \(pending.count) assignments. Review and promote them in Show."
        } catch {
            message = error.localizedDescription
        }
    }

    /// Stops any Learn in progress, for when the editor leaves the screen.
    func leave() {
        controls.cancelLearn()
        draft = nil
    }

    private func guardUnlocked() -> Bool {
        guard !isLocked else {
            controls.cancelLearn()
            message = AssignmentError.locked.errorDescription
            return false
        }
        return true
    }
}
