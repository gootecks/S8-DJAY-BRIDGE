import Foundation
import S8Views

extension RigControls {
    /// Native action names a binding may use, mapped to workspace navigation. Unknown names do nothing.
    static let pageActions: [String: RigPage] = [
        "coach": .coach, "deck": .deck, "browser": .browser, "upNext": .upNext,
        "requests": .requests, "parkingLot": .parkingLot, "queue": .nextUp
    ]

    /// The same fallbacks drive the physical inputs and the assignment editor's default labels.
    static let displayButtonActions = [
        2: "coach", 3: "deck", 5: "previousPage", 6: "browser", 7: "upNext", 8: "nextPage"
    ]

    /// Runs one named action on `side`. Navigation only: never loads a track or sends hardware output.
    /// `delta` is the signed detent count for `move`; a button press moves one step.
    static func run(_ name: String, delta: Int = 1, on side: PanelSide, workspace: RigWorkspace?) {
        guard let workspace else { return }
        switch name {
        case "nextPage": workspace.step(1, on: side)
        case "previousPage": workspace.step(-1, on: side)
        case "close": workspace.close(side)
        case "move": workspace.browse(delta, on: side)
        default:
            if let page = pageActions[name] {
                workspace.show(page, on: side)
            }
        }
    }
}
