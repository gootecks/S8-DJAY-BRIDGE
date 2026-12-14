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

extension RigWorkspace {
    /// Applies one bridge line. Unknown or malformed lines are ignored.
    ///
    /// Deck selection and the conventional display events apply in every mode. Browse and press events
    /// belong to native mode only, so with native off the workspace never consumes them.
    func handle(_ line: String) {
        guard let event = RigWorkspaceEvent(line) else { return }
        switch event {
        case let .deck(side, deck):
            physical(deck, on: side)
        case let .button(side, slot, down):
            if down {
                pressButton(slot, on: side)
            }
        case let .encoder(side, encoder, delta):
            turnEncoder(encoder, delta, on: side)
        case let .browse(side, delta):
            if native {
                browse(delta, on: side)
            }
        case let .press(side, down):
            if native {
                press(down: down, on: side)
            }
        }
    }

    private func pressButton(_ slot: Int, on side: S8Views.PanelSide) {
        switch slot {
        case 5: step(-1, on: side)
        case 8: step(1, on: side)
        default: showDirect(slot: slot, on: side)
        }
    }

    /// One highlight step per detent: the delta's magnitude counts, bounded per event.
    private func turnEncoder(_ encoder: Int, _ delta: Int, on side: S8Views.PanelSide) {
        let detents = Self.clampedDetents(delta)
        guard encoder == 1, detents != 0, page(side).showsList else { return }
        browser(side).move(detents, on: page(side))
    }

    /// A press cancels and returns to the base page. It never loads a track.
    private func press(down: Bool, on side: S8Views.PanelSide) {
        let wasPressed = isPressed(side)
        setPressed(down, on: side)
        if down, !wasPressed {
            close(side)
        }
    }
}
