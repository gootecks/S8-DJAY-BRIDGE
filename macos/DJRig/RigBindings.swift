import Foundation
import S8Views

/// Where a binding applies. Resolution order is the declaration order: the first scope with a match wins.
enum RigScope: String, Codable, CaseIterable {
    /// `match` is a modifier name; active while a control bound to `modifier:NAME` is held.
    case modifier
    /// `match` is a page raw value (or `*`).
    case page
    case workspace
    case profile
    /// `match` is a device name, `*` for any.
    case device
}

enum RigBindingError: Error, Equatable, LocalizedError {
    case invalidID(String)
    case invalidControl(String)
    case invalidMatch(String)
    case invalidNative(String)
    case invalidMIDI(String)
    case noAction(String)
    case reservedControl(String)
    case protectedControl(String)
    case parameterRequiresEncoder(String)
    case holdRequiresRelease(String)
    case duplicateBinding(String)
    case duplicateMacro(String)
    case unknownMacro(String)
    case invalidMacro(String)
    case macroCycle(String)

    var errorDescription: String? {
        switch self {
        case let .invalidID(value): "Invalid id “\(value)”."
        case let .invalidControl(value): "Unknown control “\(value)”."
        case let .invalidMatch(value): "Invalid match “\(value)”."
        case let .invalidNative(value): "Unknown native action “\(value)”."
        case let .invalidMIDI(value): "Invalid MIDI address “\(value)”. Use midi.CHANNEL.note.N or midi.CHANNEL.cc.N."
        case let .noAction(value): "Binding “\(value)” needs a native action, a MIDI output or both."
        case let .reservedControl(value): "“\(value)” is reserved for Native Instruments."
        case let .protectedControl(value): "“\(value)” is a protected control. Enable the override to bind it."
        case let .parameterRequiresEncoder(value):
            "“\(value)” cannot adjust the current page parameter. Choose an under-screen encoder (1–4)."
        case let .holdRequiresRelease(value): "“\(value)” does not send a release. Use a button or MIDI note for holds."
        case let .duplicateBinding(value): "Another binding already claims “\(value)” in that scope."
        case let .duplicateMacro(value): "Macro id “\(value)” is used twice."
        case let .unknownMacro(value): "Macro “\(value)” does not exist."
        case let .invalidMacro(value): "Invalid macro: \(value)."
        case let .macroCycle(value): "Macro “\(value)” calls itself."
        }
    }
}

/// How a control reports: decides ownership on release and how a value maps onto MIDI.
enum RigControlKind: Equatable {
    /// Down (value > 0) and up (0): buttons, press, MIDI notes.
    case momentary
    /// Signed detents: encoders and browse.
    case relative
    /// 0...127 levels: MIDI cc.
    case absolute
    /// One-shot selection: the deck selector.
    case discrete
}

struct RigBinding: Codable, Equatable, Identifiable {
    static let pageParameter = "pageParameter"
    static let nativeActions = [
        "nextPage", "previousPage", "close", "coach", "browser", "deck", "upNext", "requests", "parkingLot",
        "audience", "move", "queue", pageParameter
    ]
    static let sides: Set<String> = ["left", "right"]

    var id: String
    var control: String
    var scope: RigScope
    var match: String
    var native: String?
    var midi: String?
    var protectedOverride: Bool

    init(
        id: String = UUID().uuidString,
        control: String,
        scope: RigScope,
        match: String,
        native: String? = nil,
        midi: String? = nil,
        protectedOverride: Bool = false
    ) {
        self.id = id
        self.control = control
        self.scope = scope
        self.match = match
        self.native = native
        self.midi = midi
        self.protectedOverride = protectedOverride
    }

    func validate() throws {
        guard Self.isValidName(id, max: 64) else { throw RigBindingError.invalidID(id) }
        guard Self.isValidControl(control) else {
            if AssignmentCatalog.isReservedButton(control) {
                throw RigBindingError.reservedControl(control)
            }
            throw RigBindingError.invalidControl(control)
        }
        guard match == "*" || Self.isValidName(match, max: 64) else { throw RigBindingError.invalidMatch(match) }
        if scope == .modifier, match == "*" {
            throw RigBindingError.invalidMatch(match)
        }
        if native == nil, midi == nil {
            throw RigBindingError.noAction(id)
        }
        try validateNative()
        if let midi, !Self.isValidMIDI(midi) {
            throw RigBindingError.invalidMIDI(midi)
        }
        if Self.isProtected(control: control), !protectedOverride {
            throw RigBindingError.protectedControl(control)
        }
    }

    private func validateNative() throws {
        guard let native else { return }
        guard Self.isValidNative(native) else { throw RigBindingError.invalidNative(native) }
        if native == Self.pageParameter, !Self.supportsPageParameter(on: control) {
            throw RigBindingError.parameterRequiresEncoder(control)
        }
    }

    /// Macro name this binding starts, if any.
    var macroID: String? {
        Self.suffix(native, prefix: "macro:")
    }

    /// Modifier name this binding holds, if any.
    var modifierName: String? {
        Self.suffix(native, prefix: "modifier:")
    }

    // MARK: Shared validation

    static func isValidName(_ value: String, max: Int) -> Bool {
        !value.isEmpty && value.utf8.count <= max && value.utf8.allSatisfy {
            ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x41 && $0 <= 0x5A) || ($0 >= 0x61 && $0 <= 0x7A)
                || $0 == 0x5F || $0 == 0x2D || $0 == 0x2E
        }
    }

    static func isValidNative(_ value: String) -> Bool {
        if nativeActions.contains(value) {
            return true
        }
        if let name = suffix(value, prefix: "macro:") {
            return isValidName(name, max: 64)
        }
        if let name = suffix(value, prefix: "modifier:") {
            return isValidName(name, max: 32)
        }
        return false
    }

    static func isValidMIDI(_ value: String) -> Bool {
        parseMIDI(value) != nil
    }

    /// `midi.CHANNEL.note|cc.NUMBER`, channel 1-16, number 0-127.
    static func parseMIDI(_ value: String) -> BindingAddress? {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4, parts[0] == "midi", parts[2] == "note" || parts[2] == "cc",
              let channel = Int(parts[1]), (1 ... 16).contains(channel),
              let number = Int(parts[3]), (0 ... 127).contains(number),
              String(channel) == parts[1], String(number) == parts[3]
        else { return nil }
        return BindingAddress(channel: channel, isNote: parts[2] == "note", number: number)
    }

    static func isValidControl(_ value: String) -> Bool {
        kind(of: value) != nil
    }

    /// Only the four bridge-reported screen encoders on each side supply page parameter detents.
    static func supportsPageParameter(on control: String) -> Bool {
        let parts = control.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, sides.contains(String(parts[0])), parts[1] == "encoder",
              let slot = Int(parts[2]), (1 ... 4).contains(slot)
        else { return false }
        return String(slot) == parts[2]
    }

    /// The control's reporting kind, or nil when the address is not a control.
    static func kind(of control: String) -> RigControlKind? {
        if let midi = parseMIDI(control) {
            return midi.isNote ? .momentary : .absolute
        }
        let parts = control.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2, sides.contains(String(parts[0])) else { return nil }
        return parts.count == 2 ? sideKind(parts[1]) : slotKind(parts)
    }

    private static func sideKind(_ name: Substring) -> RigControlKind? {
        switch name {
        case "browse": .relative
        case "press": .momentary
        case "deck": .discrete
        default: nil
        }
    }

    private static func slotKind(_ parts: [Substring]) -> RigControlKind? {
        guard parts.count == 3, let slot = Int(parts[2]), (1 ... 8).contains(slot), String(slot) == parts[2] else {
            return nil
        }
        switch parts[1] {
        case "button": return ButtonSlots.reserved[slot] == nil ? .momentary : nil
        case "encoder": return .relative
        default: return nil
        }
    }

    /// The deck selector keeps its established function unless a binding deliberately overrides it.
    static func isProtected(control: String) -> Bool {
        control == "left.deck" || control == "right.deck"
    }

    private static func suffix(_ value: String?, prefix: String) -> String? {
        guard let value, value.hasPrefix(prefix) else { return nil }
        return String(value.dropFirst(prefix.count))
    }
}

struct BindingAddress: Equatable {
    var channel: Int
    var isNote: Bool
    var number: Int
}

/// Validates every binding and macro, then the references between them.
func validateActions(bindings: [RigBinding], macros: [RigMacro]) throws {
    var macroIDs = Set<String>()
    for macro in macros {
        try macro.validate()
        guard macroIDs.insert(macro.id).inserted else { throw RigBindingError.duplicateMacro(macro.id) }
    }
    let requiresRelease = try macrosRequiringRelease(macros)

    var ids = Set<String>()
    var claims = Set<String>()
    for binding in bindings {
        try binding.validate()
        guard ids.insert(binding.id).inserted else { throw RigBindingError.invalidID(binding.id) }
        let claim = "\(binding.scope.rawValue)|\(binding.match)|\(binding.control)"
        guard claims.insert(claim).inserted else { throw RigBindingError.duplicateBinding(binding.control) }
        if let macro = binding.macroID {
            guard macroIDs.contains(macro) else { throw RigBindingError.unknownMacro(macro) }
            if requiresRelease.contains(macro), RigBinding.kind(of: binding.control) != .momentary {
                throw RigBindingError.holdRequiresRelease(binding.control)
            }
        }
    }
}

/// Walks each call once, rejecting cycles and propagating hold requirements back to callers.
private func macrosRequiringRelease(_ macros: [RigMacro]) throws -> Set<String> {
    let graph = Dictionary(uniqueKeysWithValues: macros.map { ($0.id, $0.calledMacroIDs) })
    var holds = Set(macros.lazy.filter { $0.steps.contains(where: containsHold) }.map(\.id))
    var visiting = Set<String>()
    var done = Set<String>()
    func visit(_ id: String) throws {
        guard !done.contains(id) else { return }
        guard visiting.insert(id).inserted else { throw RigBindingError.macroCycle(id) }
        for next in graph[id] ?? [] {
            guard graph[next] != nil else { throw RigBindingError.unknownMacro(next) }
            try visit(next)
            if holds.contains(next) {
                holds.insert(id)
            }
        }
        visiting.remove(id)
        done.insert(id)
    }
    for macro in macros {
        try visit(macro.id)
    }
    return holds
}

private func containsHold(_ step: RigMacroStep) -> Bool {
    if step.kind == .hold {
        return true
    }
    guard step.kind == .branch else { return false }
    return step.then?.contains(where: containsHold) == true || step.otherwise?.contains(where: containsHold) == true
}
