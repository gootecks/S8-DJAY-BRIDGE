import Foundation
import S8Control
import S8Views

/// A line from the bridge: `S8_CONTROL` display events and the native `S8_RIG` events.
/// `PanelSide` is spelled out because S8Control and S8Views each declare one.
enum RigWorkspaceEvent: Equatable {
    case button(side: S8Views.PanelSide, slot: Int, down: Bool)
    case encoder(side: S8Views.PanelSide, encoder: Int, delta: Int)
    case deck(side: S8Views.PanelSide, deck: Int)
    case browse(side: S8Views.PanelSide, delta: Int)
    case press(side: S8Views.PanelSide, down: Bool)

    static let rigPrefix = "S8_RIG "

    init?(_ line: String) {
        if let control = ControlEvent.parse(line) {
            self.init(control)
        } else if line.hasPrefix(Self.rigPrefix) {
            self.init(rig: line.dropFirst(Self.rigPrefix.count))
        } else {
            return nil
        }
    }

    private init(_ control: ControlEvent) {
        switch control {
        case let .displayButton(side, slot, down):
            self = .button(side: Self.side(side), slot: slot, down: down)
        case let .screenEncoder(side, encoder, delta):
            self = .encoder(side: Self.side(side), encoder: encoder, delta: delta)
        }
    }

    private static func side(_ side: S8Control.PanelSide) -> S8Views.PanelSide {
        side == .left ? .left : .right
    }

    private init?(rig body: Substring) {
        let fields = body.split(separator: " ", omittingEmptySubsequences: true)
        guard fields.count == 3, let side = Self.side(fields[1]) else { return nil }
        switch fields[0] {
        case "deck":
            guard let deck = Int(fields[2]), side.workspaceDecks.contains(deck) else { return nil }
            self = .deck(side: side, deck: deck)
        case "browse":
            guard let delta = Int(fields[2]) else { return nil }
            self = .browse(side: side, delta: delta)
        case "press":
            guard let down = Self.edge(fields[2]) else { return nil }
            self = .press(side: side, down: down)
        default:
            return nil
        }
    }

    private static func side(_ field: Substring) -> S8Views.PanelSide? {
        switch field {
        case "left": .left
        case "right": .right
        default: nil
        }
    }

    private static func edge(_ field: Substring) -> Bool? {
        switch field {
        case "down": true
        case "up": false
        default: nil
        }
    }
}

/// Carries raw counts only for a continuous turn on one Audience encoder.
@MainActor
struct RigAudienceEncoder {
    private var accumulator = EncoderAccumulator()
    private var context: RigContext?
    private var lastTurn: TimeInterval?

    mutating func add(
        _ delta: Int, on side: S8Views.PanelSide, encoder: Int, context: RigContext?, at now: TimeInterval
    ) -> Int {
        if self.context != context || lastTurn.map({ now - $0 >= 0.25 }) == true {
            accumulator = EncoderAccumulator()
        }
        self.context = context
        lastTurn = now
        let limit = RigWorkspace.maxDetentsPerEvent * EncoderAccumulator.countsPerRow
        return accumulator.add(side: side == .left ? .left : .right, encoder: encoder,
                               delta: min(max(delta, -limit), limit))
    }
}

extension RigWorkspace {
    /// Applies one bridge line. Unknown or malformed lines are ignored.
    ///
    /// Deck selection and display buttons are independent of Browse knob ownership.
    /// Explicit encoder assignments and list actions are handled upstream by `RigControls`.
    func handle(_ line: String, at now: TimeInterval? = nil, audienceContext: RigContext? = nil) {
        guard let event = RigWorkspaceEvent(line) else { return }
        switch event {
        case let .deck(side, deck):
            physical(deck, on: side)
        case let .button(side, slot, down):
            if !handleAudienceButton(slot, down: down, on: side), down {
                pressButton(slot, on: side)
            }
        case let .encoder(side, encoder, delta):
            handleAudienceEncoder(encoder, delta: delta, on: side, context: audienceContext, at: now)
        case let .browse(side, delta):
            if browseRoute.owns(side) {
                browse(delta, on: side)
            }
        case let .press(side, down):
            if browseRoute.owns(side) {
                handleBrowsePress(down: down, on: side)
            }
        }
    }

    func resetAudienceEncoders(on side: S8Views.PanelSide? = nil, encoder: Int? = nil) {
        if let side, let encoder {
            audienceEncoders[side]?.removeValue(forKey: encoder)
        } else if let side {
            audienceEncoders.removeValue(forKey: side)
        } else {
            audienceEncoders.removeAll(keepingCapacity: true)
        }
    }

    private func handleAudienceButton(_ slot: Int, down: Bool, on side: S8Views.PanelSide) -> Bool {
        guard page(side) == .audience, audience?.handleAudienceButton(slot, down: down) == true else { return false }
        if down {
            resetAudienceEncoders()
        }
        return true
    }

    private func handleAudienceEncoder(
        _ encoder: Int, delta: Int, on side: S8Views.PanelSide, context: RigContext?, at now: TimeInterval?
    ) {
        guard page(side) == .audience, let audience, audience.armed, (1 ... 3).contains(encoder), delta != 0 else {
            return
        }
        let rows = audienceEncoders[side, default: [:]][encoder, default: RigAudienceEncoder()]
            .add(delta, on: side, encoder: encoder, context: context, at: now ?? ProcessInfo.processInfo.systemUptime)
        if rows != 0 {
            audience.handleAudienceTurn(encoder, clockwise: rows > 0)
        }
    }

    private func pressButton(_ slot: Int, on side: S8Views.PanelSide) {
        guard let action = RigControls.displayButtonActions[slot] else { return }
        RigControls.run(action, on: side, workspace: self)
    }
}
