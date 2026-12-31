import Foundation
import S8Views

/// Every control the editor can address on the S8 surface, in display order.
enum AssignmentCatalog {
    static let sides = ["left", "right"]

    static var controls: [String] {
        sides.flatMap { side in
            ButtonSlots.usable.map { "\(side).button.\($0)" }
                + (1 ... 8).map { "\(side).encoder.\($0)" }
                + ["\(side).browse", "\(side).press", "\(side).deck"]
        }
    }

    static func displayButton(_ control: String) -> (side: PanelSide, slot: Int)? {
        let parts = control.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[1] == "button", let slot = Int(parts[2]),
              (1 ... ButtonSlots.count).contains(slot), String(slot) == parts[2]
        else { return nil }
        switch parts[0] {
        case "left": return (.left, slot)
        case "right": return (.right, slot)
        default: return nil
        }
    }

    static func isReservedButton(_ control: String) -> Bool {
        guard let button = displayButton(control) else { return false }
        return ButtonSlots.reserved[button.slot] != nil
    }

    /// A display label for the unassigned button, not a native binding action.
    @MainActor
    static func displayButtonDefaultLabel(_ slot: Int, on page: RigPage) -> String? {
        guard let action = RigControls.displayButtonActions[slot] else { return nil }
        return switch (page, slot) {
        case (.audience, 2): "Arm / Stop"
        case (.audience, 3): "Blackout / Resume"
        default: actionLabel(action)
        }
    }

    @MainActor
    static func actionLabel(_ action: String) -> String {
        switch action {
        case "previousPage": "Previous page"
        case "nextPage": "Next page"
        case "close": "Close overlay"
        case "move": "Move selection"
        case RigBinding.pageParameter: "Current page parameter"
        default: RigControls.pageActions[action]?.title.capitalized ?? action
        }
    }

    @MainActor
    static func targetLabel(_ binding: RigBinding) -> String {
        [binding.native.map(actionLabel), binding.midi.map(label)].compactMap { $0 }.joined(separator: " + ")
    }

    @MainActor
    static func resolve(
        _ control: String, in show: ShowDocument, page: RigPage, modifiers: Set<String>, device: String = "s8"
    ) -> RigBinding? {
        let context = RigContext(
            modifiers: modifiers, page: page.rawValue, workspace: show.workspace, profile: show.profile, device: device
        )
        return RigResolver.resolve(control: control, context: context, bindings: show.bindings)
    }

    /// "Left button 2", "Right browse", "MIDI ch 1 note 64".
    static func label(_ control: String) -> String {
        if let midi = AssignmentMidi(control) {
            return "MIDI ch \(midi.channel) \(midi.kind.rawValue) \(midi.number)"
        }
        let parts = control.split(separator: ".").map(String.init)
        guard let side = parts.first, parts.count >= 2 else { return control }
        return ([side.capitalized] + parts.dropFirst()).joined(separator: " ")
    }

    /// Native choices for this control, retaining the current action even when it is no longer eligible.
    static func nativeChoices(control: String, macros: [RigMacro], current: String) -> [String] {
        let hasDetents = RigBinding.supportsPageParameter(on: control)
        let actions = RigBinding.nativeActions.filter { hasDetents || $0 != RigBinding.pageParameter }
        var choices = actions + macros.map { "macro:\($0.id)" }
        if !current.isEmpty, !choices.contains(current) {
            choices.append(current)
        }
        return choices
    }

    /// The page a control's side currently shows, used as the default match for page scope.
    @MainActor
    static func currentPage(of control: String, workspace: RigWorkspace) -> String {
        let side: PanelSide = control.hasPrefix("right") ? .right : .left
        return workspace.page(side).rawValue
    }
}
