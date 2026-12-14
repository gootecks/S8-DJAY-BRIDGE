import Foundation
import S8Views

/// Every control the editor can address on the S8 surface, in display order.
enum AssignmentCatalog {
    static let sides = ["left", "right"]

    static var controls: [String] {
        sides.flatMap { side in
            (1 ... 8).map { "\(side).button.\($0)" }
                + (1 ... 8).map { "\(side).encoder.\($0)" }
                + ["\(side).browse", "\(side).press"]
        }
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

    /// Native choices: fixed actions, every macro by id, and the current value when it is custom.
    static func nativeChoices(macros: [RigMacro], current: String) -> [String] {
        var choices = RigBinding.nativeActions + macros.map { "macro:\($0.id)" }
        if !current.isEmpty, !choices.contains(current) {
            choices.append(current)
        }
        return choices
    }

    /// The page a control's side currently shows, used as the default match for page scope.
    @MainActor
    static func currentPage(of control: String, workspace: RigWorkspace) -> String {
        let side: PanelSide = control.hasPrefix("right") ? .right : .left
        let surface = workspace.surfaces[side]
        return (surface?.overlay ?? surface?.pinnedPage ?? RigWorkspace.defaultPage).rawValue
    }
}
