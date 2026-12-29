import Combine
import Foundation
import S8Views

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
    @Published private(set) var editorRequest = 0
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
        // @Published emits before it stores. Use the emitted documents so the next edit sees the new preview.
        shows.$active.combineLatest(shows.$staged)
            .dropFirst()
            .sink { [weak self] active, staged in self?.showChanged((staged ?? active).bindings) }
            .store(in: &cancellables)
    }

    /// The preview being edited: a staged show when one exists, otherwise the live one.
    var current: ShowDocument {
        shows.staged ?? shows.active
    }

    /// Project the same show layers that Stage would write without changing the live configuration.
    var pendingEffective: ShowDocument {
        var preview = current
        preview.bindings = pending
        return preview.effective
    }

    var isLocked: Bool {
        preflight.locked || shows.isLocked()
    }

    var dirty: Bool {
        pending != base
    }

    var hasUnstagedWork: Bool {
        dirty || draft != nil
    }

    var conflicts: Set<String> {
        AssignmentEdit.conflicts(in: pending)
    }

    /// Unsaved edits are kept when a different show is staged or made live; a clean editor follows the preview.
    private func showChanged(_ bindings: [RigBinding]) {
        guard bindings != base else { return }
        guard !dirty || pending == bindings else {
            message = "The show changed. Your unstaged edits are kept."
            return
        }
        base = bindings
        if pending != bindings {
            pending = bindings
        }
        staged = false
    }

    func add() {
        guard guardUnlocked() else { return }
        controls.cancelLearn()
        openEditor(AssignmentDraft())
        message = nil
    }

    func edit(_ binding: RigBinding) {
        guard guardUnlocked() else { return }
        if let button = AssignmentCatalog.displayButton(binding.control), ButtonSlots.usable.contains(button.slot) {
            editDisplayButton(button.slot, on: button.side, binding: binding)
            return
        }
        controls.cancelLearn()
        openEditor(AssignmentDraft(binding))
        message = nil
    }

    /// Starts Learn. The next physical or external control fills the draft, or opens a new one.
    func learn() {
        guard guardUnlocked(), draft?.fixedControl == nil else { return }
        message = "Press a control on the S8 or the selected MIDI input."
        controls.beginLearn { [weak self] input in self?.captured(input) }
    }

    func cancelLearn() {
        controls.cancelLearn()
        message = nil
    }

    private func captured(_ input: RigControlInput) {
        guard !isLocked else { return }
        let control = input.control
        guard !AssignmentCatalog.isReservedButton(control) else {
            message = AssignmentError.reservedButton.errorDescription
            return
        }
        var next = draft ?? AssignmentDraft()
        next.control = control
        let page = workspace.page(input.side ?? controls.lastSide)
        if next.id == nil, let existing = AssignmentCatalog.resolve(
            control, in: pendingEffective, page: page, modifiers: controls.modifiers, device: input.device
        ) {
            message = "\(AssignmentCatalog.label(control)) is already assigned. Editing that assignment."
            next = AssignmentDraft(existing, inherited: !pending.contains { $0.id == existing.id })
        } else {
            if next.id == nil {
                if let role = input.role {
                    next.scope = .device
                    next.match = role.rawValue
                } else if next.scope == .page {
                    next.match = page.rawValue
                }
            }
            message = "Learned \(AssignmentCatalog.label(control))."
        }
        if AssignmentCatalog.displayButton(control) != nil {
            next.fixedControl = control
        }
        openEditor(next)
    }

    func setControl(_ control: String) {
        guard var next = draft, next.fixedControl == nil else { return }
        next.control = control
        if next.scope == .page, next.id == nil {
            next.match = AssignmentCatalog.currentPage(of: control, workspace: workspace)
        }
        draft = next
    }

    func editDisplayButton(_ slot: Int, on side: PanelSide, binding: RigBinding? = nil) {
        guard guardUnlocked(), let action = RigControls.displayButtonActions[slot] else { return }
        let control = "\(side.workspaceName).button.\(slot)"
        controls.cancelLearn()
        var next: AssignmentDraft
        if let binding {
            guard binding.control == control else { return }
            if pending.contains(binding) {
                next = AssignmentDraft(binding)
            } else {
                guard pendingEffective.bindings.contains(binding) else { return }
                next = AssignmentDraft(binding, inherited: true)
            }
        } else {
            next = AssignmentDraft()
            next.control = control
            next.match = workspace.page(side).rawValue
            next.native = action
        }
        next.fixedControl = control
        openEditor(next)
        message = nil
    }

    private func openEditor(_ next: AssignmentDraft) {
        draft = next
        editorRequest += 1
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
        guard var current = draft else { return }
        current.control = current.fixedControl ?? current.control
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
            message = "Removed \(AssignmentCatalog.label(binding.control)). Stage, then promote in Show to apply."
        } catch {
            message = error.localizedDescription
        }
    }

    /// Discards every unstaged edit.
    func revert() {
        guard guardUnlocked() else { return }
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
