import Foundation
import struct S8Control.EncoderAccumulator
import S8Views

/// Carries sub-row counts only during one continuous screen-encoder turn.
@MainActor
struct RigListEncoder {
    struct Context: Equatable {
        let control: String
        let route: RigContext
        let binding: RigBinding?
        let deck: Int
        let source: BrowserSource?
    }

    private(set) var context: Context?
    private var lastTurn: TimeInterval = 0
    private var accumulator = EncoderAccumulator()

    mutating func add(_ delta: Int, side: PanelSide, slot: Int, context: Context, at now: TimeInterval) -> Int {
        guard delta != 0 else { return 0 }
        // Reports arriving within a quarter second belong to the same turn.
        if self.context != context || now - lastTurn >= 0.25 {
            accumulator = EncoderAccumulator()
        }
        self.context = context
        lastTurn = now
        // A raw report can be at most half a revolution. Bound larger inputs before adding to the remainder.
        let limit = RigWorkspace.maxDetentsPerEvent * EncoderAccumulator.countsPerRow
        let counts = min(max(delta, -limit), limit)
        return accumulator.add(side: side == .left ? .left : .right, encoder: slot, delta: counts)
    }
}

extension RigControls {
    /// Native action names a binding may use, mapped to workspace navigation. Unknown names do nothing.
    static let pageActions: [String: RigPage] = [
        "coach": .coach, "deck": .deck, "browser": .browser, "upNext": .upNext,
        "requests": .requests, "parkingLot": .parkingLot, "audience": .audience, "queue": .nextUp
    ]

    /// The same fallbacks drive the physical inputs and the assignment editor's default labels.
    static let displayButtonActions = [
        2: "coach", 3: "deck", 5: "previousPage", 6: "browser", 7: "upNext", 8: "nextPage"
    ]

    /// Runs one named action on `side`, never loading a track or sending hardware output.
    /// List actions receive signed rows, waveform zoom receives raw counts, and a button press moves one step.
    static func run(_ name: String, delta: Int = 1, on side: PanelSide, workspace: RigWorkspace?) {
        guard let workspace else { return }
        switch name {
        case "nextPage": workspace.step(1, on: side)
        case "previousPage": workspace.step(-1, on: side)
        case "close": workspace.close(side)
        case "move": workspace.browse(delta, on: side)
        case RigBinding.pageParameter: adjustPageParameter(delta, on: side, workspace: workspace)
        default:
            if let page = pageActions[name] {
                workspace.show(page, on: side)
            }
        }
    }

    private static func adjustPageParameter(_ delta: Int, on side: PanelSide, workspace: RigWorkspace) {
        guard delta != 0 else { return }
        let page = workspace.page(side)
        if page == .deck {
            workspace.turnWaveform(delta, on: side)
        } else if page.showsList {
            let browser = workspace.browser(side)
            // Linked browsing belongs to the Browse knob, not an under-screen encoder assignment.
            guard page != .browser || browser.source != .linked else { return }
            browser.move(RigWorkspace.clampedDetents(delta), on: page)
        }
    }
}
