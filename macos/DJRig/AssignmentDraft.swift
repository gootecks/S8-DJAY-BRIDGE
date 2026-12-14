import Foundation

/// Why an assignment edit was refused. Shown verbatim in the editor.
enum AssignmentError: LocalizedError, Equatable {
    case locked
    case noControl
    case noAction
    case reservedButton
    case conflict(String)
    case unknown(String)

    var errorDescription: String? {
        switch self {
        case .locked: "Performance Lock is on. Unlock before editing assignments."
        case .noControl: "Choose a control: press Learn or pick one."
        case .noAction: "Choose a native action, a MIDI output, or both."
        case .reservedButton: "Buttons 1 and 4 are reserved for Native Instruments."
        case let .conflict(control): "\(control) already has an assignment with this scope and match."
        case let .unknown(id): "Assignment \(id) no longer exists."
        }
    }
}

/// A MIDI note or controller number written as `midi.CHANNEL.note.NUMBER` or `midi.CHANNEL.cc.NUMBER`.
struct AssignmentMidi: Equatable {
    enum Kind: String, CaseIterable {
        case note
        case controller = "cc"
    }

    var channel = 1
    var kind = Kind.note
    var number = 64

    init(channel: Int = 1, kind: Kind = .note, number: Int = 64) {
        self.channel = channel
        self.kind = kind
        self.number = number
    }

    init?(_ text: String) {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 4, parts[0] == "midi", let channel = Int(parts[1]),
              let kind = Kind(rawValue: parts[2]), let number = Int(parts[3]),
              (1 ... 16).contains(channel), (0 ... 127).contains(number)
        else { return nil }
        self.init(channel: channel, kind: kind, number: number)
    }

    var text: String {
        "midi.\(min(max(channel, 1), 16)).\(kind.rawValue).\(min(max(number, 0), 127))"
    }
}

/// Editable copy of one binding. Free text survives a round trip so a binding the editor
/// cannot describe (a custom native name or MIDI string) is never rewritten by opening it.
struct AssignmentDraft: Equatable {
    /// `nil` while adding a local binding; otherwise the local binding being replaced.
    var id: String?
    private var inheritedID: String?
    var control = ""
    var scope = RigScope.page
    var match = ""
    var native = ""
    var midi = ""
    var protectedOverride = false
    /// Panel editing fixes the physical input; a generic draft can still use the control picker and Learn.
    var fixedControl: String?

    init() {}

    init(_ binding: RigBinding, inherited: Bool = false) {
        id = inherited ? nil : binding.id
        inheritedID = inherited ? binding.id : nil
        control = binding.control
        scope = binding.scope
        match = binding.match
        native = binding.native ?? ""
        midi = binding.midi ?? ""
        protectedOverride = binding.protectedOverride
    }

    /// The binding this draft describes, keeping the id of the one being edited.
    func binding(protectedOverride override: Bool? = nil) -> RigBinding {
        let trimmed = match.trimmingCharacters(in: .whitespaces)
        let effectiveMatch = scope == .device && trimmed.isEmpty ? "*" : trimmed
        let flag = override ?? protectedOverride
        if let id = id ?? inheritedID {
            return RigBinding(
                id: id, control: control, scope: scope, match: effectiveMatch,
                native: native.isEmpty ? nil : native, midi: midi.isEmpty ? nil : midi, protectedOverride: flag
            )
        }
        return RigBinding(
            control: control, scope: scope, match: effectiveMatch,
            native: native.isEmpty ? nil : native, midi: midi.isEmpty ? nil : midi, protectedOverride: flag
        )
    }

    /// True when the binding is only legal as a deliberate override of a protected function.
    var requiresOverride: Bool {
        !control.isEmpty && RigBinding.isProtected(control: control)
    }

    /// Human message for the first problem, or `nil` when the draft can be committed.
    var problem: String? {
        if control.isEmpty {
            return AssignmentError.noControl.errorDescription
        }
        if AssignmentCatalog.isReservedButton(control) {
            return AssignmentError.reservedButton.errorDescription
        }
        if native.isEmpty, midi.isEmpty {
            return AssignmentError.noAction.errorDescription
        }
        do {
            try binding().validate()
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}

/// Pure list edits, shared by the Learn flow and the form so both stage identical results.
enum AssignmentEdit {
    private static func key(_ binding: RigBinding) -> String {
        "\(binding.control)|\(binding.scope.rawValue)|\(binding.match)"
    }

    /// Adds a new binding or replaces the one the draft was opened from, in place.
    static func commit(_ draft: AssignmentDraft, into list: [RigBinding], locked: Bool) throws -> [RigBinding] {
        guard !locked else { throw AssignmentError.locked }
        guard !draft.control.isEmpty else { throw AssignmentError.noControl }
        guard !AssignmentCatalog.isReservedButton(draft.control) else { throw AssignmentError.reservedButton }
        guard !draft.native.isEmpty || !draft.midi.isEmpty else { throw AssignmentError.noAction }
        let binding = draft.binding()
        try binding.validate()
        var result = list
        if let id = draft.id {
            guard let index = result.firstIndex(where: { $0.id == id }) else { throw AssignmentError.unknown(id) }
            guard !result.contains(where: { $0.id != id && key($0) == key(binding) }) else {
                throw AssignmentError.conflict(binding.control)
            }
            result[index] = binding
        } else {
            guard !result.contains(where: { $0.id == binding.id || key($0) == key(binding) }) else {
                throw AssignmentError.conflict(binding.control)
            }
            result.append(binding)
        }
        return result
    }

    static func remove(id: String, from list: [RigBinding], locked: Bool) throws -> [RigBinding] {
        guard !locked else { throw AssignmentError.locked }
        guard list.contains(where: { $0.id == id }) else { throw AssignmentError.unknown(id) }
        return list.filter { $0.id != id }
    }

    /// Bindings sharing a control, scope and match with another one, keyed by that triple.
    static func conflicts(in list: [RigBinding]) -> Set<String> {
        var duplicates = Set<String>()
        var keys = Set<String>()
        for binding in list where !keys.insert(key(binding)).inserted {
            duplicates.insert(key(binding))
        }
        return Set(list.filter { duplicates.contains(key($0)) }.map(\.id))
    }
}
