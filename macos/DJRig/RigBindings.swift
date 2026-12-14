import Foundation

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
    case protectedControl(String)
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
        case let .protectedControl(value): "“\(value)” is a protected control. Enable the override to bind it."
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
    static let nativeActions = [
        "nextPage", "previousPage", "close", "coach", "browser", "deck", "upNext", "requests", "parkingLot",
        "move", "queue"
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
        guard Self.isValidControl(control) else { throw RigBindingError.invalidControl(control) }
        guard match == "*" || Self.isValidName(match, max: 64) else { throw RigBindingError.invalidMatch(match) }
        if scope == .modifier, match == "*" {
            throw RigBindingError.invalidMatch(match)
        }
        if native == nil, midi == nil {
            throw RigBindingError.noAction(id)
        }
        if let native, !Self.isValidNative(native) {
            throw RigBindingError.invalidNative(native)
        }
        if let midi, !Self.isValidMIDI(midi) {
            throw RigBindingError.invalidMIDI(midi)
        }
        if Self.isProtected(control: control), !protectedOverride {
            throw RigBindingError.protectedControl(control)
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
        case "button": return .momentary
        case "encoder": return .relative
        default: return nil
        }
    }

    /// Display buttons 1 (colour settings) and 4 (template switch) and the deck selector keep their
    /// established functions unless a binding deliberately overrides them.
    static func isProtected(control: String) -> Bool {
        guard kind(of: control) != nil, !control.hasPrefix("midi.") else { return false }
        return control.hasSuffix(".button.1") || control.hasSuffix(".button.4") || control.hasSuffix(".deck")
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
    for macro in macros {
        for target in macro.calledMacroIDs where !macroIDs.contains(target) {
            throw RigBindingError.unknownMacro(target)
        }
    }
    try validateNoCycles(macros)

    var ids = Set<String>()
    var claims = Set<String>()
    for binding in bindings {
        try binding.validate()
        guard ids.insert(binding.id).inserted else { throw RigBindingError.invalidID(binding.id) }
        let claim = "\(binding.scope.rawValue)|\(binding.match)|\(binding.control)"
        guard claims.insert(claim).inserted else { throw RigBindingError.duplicateBinding(binding.control) }
        if let macro = binding.macroID, !macroIDs.contains(macro) {
            throw RigBindingError.unknownMacro(macro)
        }
    }
}

private func validateNoCycles(_ macros: [RigMacro]) throws {
    let graph = Dictionary(macros.map { ($0.id, $0.calledMacroIDs) }, uniquingKeysWith: { first, _ in first })
    var done = Set<String>()
    func visit(_ id: String, path: Set<String>) throws {
        if path.contains(id) {
            throw RigBindingError.macroCycle(id)
        }
        guard !done.contains(id) else { return }
        for next in graph[id] ?? [] {
            try visit(next, path: path.union([id]))
        }
        done.insert(id)
    }
    for macro in macros {
        try visit(macro.id, path: [])
    }
}
