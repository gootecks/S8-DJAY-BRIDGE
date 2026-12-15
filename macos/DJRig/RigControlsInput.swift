import Foundation
import S8Views

/// One incoming control change in the canonical `RigBinding.control` vocabulary.
///
/// Native: `left.button.2`, `right.encoder.1` (value is the signed delta), `left.browse` (delta),
/// `right.press`, `left.deck` (value is the deck). MIDI: `midi.CHANNEL.note.N` or `midi.CHANNEL.cc.N`.
/// A value of 0 is a release; anything else is a press (or a delta for encoders and browse).
struct RigControlInput: Equatable {
    static let mixTag = "mixer.mic2"

    enum Source: Equatable {
        case native
        case midi
    }

    var control: String
    var value: Int
    var source: Source
    /// Panel the event came from; nil for MIDI.
    var side: PanelSide?
    /// The physical under-screen encoder slot, distinct from the large Browse knob.
    var screenEncoder: Int?
    /// The bridge line to hand to the workspace when nothing binds this control. Nil for MIDI.
    var line: String?
    /// Equipment role of the MIDI input; nil for native events.
    var role: RigEndpointRole?

    /// The device a binding's `device` scope matches: the source role for MIDI, the S8 for native events.
    var device: String {
        role?.rawValue ?? "s8"
    }

    /// Who owns this input's holds. Native events are not an endpoint, so an S8 MIDI departure never frees them.
    var owner: String {
        role?.rawValue ?? "native"
    }

    var isPress: Bool {
        value != 0
    }

    /// Relative controls carry a delta, not an edge: they have no release and never hold ownership.
    var isRelative: Bool {
        control.contains(".encoder.") || control.hasSuffix(".browse") || control.hasSuffix(".deck")
    }

    init(
        control: String, value: Int, source: Source, side: PanelSide? = nil, line: String? = nil,
        role: RigEndpointRole? = nil, screenEncoder: Int? = nil
    ) {
        self.role = role
        self.control = control
        self.value = value
        self.source = source
        self.side = side
        self.line = line
        self.screenEncoder = screenEncoder
    }

    /// A bridge line, or nil for lines that are not control events.
    init?(line: String) {
        if line == "S8_RIG mix_tag" {
            self.init(control: Self.mixTag, value: 1, source: .native, line: line)
            return
        }
        guard let event = RigWorkspaceEvent(line) else { return nil }
        switch event {
        case let .button(side, slot, down):
            self.init(control: "\(side.workspaceName).button.\(slot)", value: down ? 1 : 0, source: .native,
                      side: side, line: line)
        case let .encoder(side, encoder, delta):
            self.init(control: "\(side.workspaceName).encoder.\(encoder)", value: delta, source: .native,
                      side: side, line: line, screenEncoder: encoder)
        case let .deck(side, deck):
            self.init(control: "\(side.workspaceName).deck", value: deck, source: .native, side: side, line: line)
        case let .browse(side, delta):
            self.init(control: "\(side.workspaceName).browse", value: delta, source: .native, side: side, line: line)
        case let .press(side, down):
            self.init(control: "\(side.workspaceName).press", value: down ? 1 : 0, source: .native,
                      side: side, line: line)
        }
    }

    /// An address from the selected input of `role`, such as `midi.1.note.64`. Malformed addresses are dropped.
    init?(address: String, value: Int, role: RigEndpointRole) {
        guard Self.isMIDIAddress(address) else { return nil }
        self.init(control: address, value: min(max(value, 0), 127), source: .midi, role: role)
    }

    static func isMIDIAddress(_ address: String) -> Bool {
        let parts = address.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4, parts[0] == "midi", parts[2] == "note" || parts[2] == "cc",
              let channel = Int(parts[1]), (1 ... 16).contains(channel),
              let number = Int(parts[3]), (0 ... 127).contains(number)
        else { return false }
        return true
    }
}
