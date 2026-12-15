import Foundation

/// What the resolver needs to know about the moment of an event.
struct RigContext: Equatable {
    var modifiers: Set<String> = []
    var page = ""
    var workspace = ""
    var profile = ""
    var device = ""
}

/// What a resolved control asks the app to do. Midi value 0 is a release (note-off).
enum RigAction: Equatable {
    case midi(String, Int)
    /// One of `RigBinding.nativeActions`; never `macro:` or `modifier:`.
    case native(String)
    case startMacro(id: String, owner: String)
    case releaseMacro(owner: String)
}

enum RigResolver {
    /// First match wins: modifier, page, workspace, profile, device. Within a scope an exact `match` beats `*`,
    /// then binding order decides. Protected controls resolve only through a deliberate override.
    static func resolve(control: String, context: RigContext, bindings: [RigBinding]) -> RigBinding? {
        guard RigBinding.isValidControl(control) else { return nil }
        let protected = RigBinding.isProtected(control: control)
        let candidates = bindings.filter { $0.control == control && (!protected || $0.protectedOverride) }
        for scope in RigScope.allCases {
            let matching = candidates.filter { $0.scope == scope && applies($0, context) }
            if let best = matching.first(where: { $0.match != "*" }) ?? matching.first {
                return best
            }
        }
        return nil
    }

    private static func applies(_ binding: RigBinding, _ context: RigContext) -> Bool {
        let value: String
        switch binding.scope {
        case .modifier: return context.modifiers.contains(binding.match)
        case .page: value = context.page
        case .workspace: value = context.workspace
        case .profile: value = context.profile
        case .device: value = context.device
        }
        return binding.match == "*" || binding.match == value
    }
}

/// Turns control events into actions and remembers what each held control owns.
///
/// A release always undoes what its own press did, whatever page, workspace or bindings are current by then, so a
/// note never sticks and is never turned off by a different binding. A duplicate down is ignored, and a MIDI
/// address held by two controls goes on once and off when the last one lets go. Holds are owned per `source`
/// (the equipment role that sent the control), so the same address on two devices is two holds, and
/// `releaseAll(source:)` frees one departed device without touching the rest.
struct RigDispatcher {
    private struct Owned {
        var control = ""
        var source = ""
        var midi: [String] = []
        var macro: String?
        var modifier: String?
    }

    private var owned: [String: Owned] = [:]
    private var midiHolds: [String: Int] = [:]

    init() {}

    var modifiers: Set<String> {
        Set(owned.values.compactMap(\.modifier))
    }

    var heldControls: [String] {
        owned.values.map(\.control).sorted()
    }

    /// The ownership key and macro owner name of a control from `source`.
    static func key(_ control: String, source: String) -> String {
        source.isEmpty ? control : "\(source)|\(control)"
    }

    func isHeld(_ control: String, source: String = "") -> Bool {
        owned[Self.key(control, source: source)] != nil
    }

    /// `value`: >0 down and 0 up for buttons, press and notes; signed detents for encoder and browse; 0-127 for cc;
    /// the deck number for deck.
    mutating func handle(
        control: String, value: Int, context: RigContext, bindings: [RigBinding], source: String = ""
    ) -> [RigAction] {
        guard let kind = RigBinding.kind(of: control) else { return [] }
        let key = Self.key(control, source: source)
        if kind == .momentary, value <= 0 {
            return release(key)
        }
        if kind == .momentary, owned[key] != nil {
            return []
        }
        if kind != .absolute, value == 0 {
            return []
        }
        var resolving = context
        resolving.modifiers = modifiers
        guard let binding = RigResolver.resolve(control: control, context: resolving, bindings: bindings) else {
            return []
        }
        return kind == .momentary
            ? press(key, control: control, source: source, binding)
            : fire(key, binding, kind: kind, value: value)
    }

    mutating func releaseAll() -> [RigAction] {
        owned.keys.sorted().flatMap { release($0) }
    }

    /// Releases only what `source` holds, in key order.
    mutating func releaseAll(source: String) -> [RigAction] {
        owned.filter { $0.value.source == source }.keys.sorted().flatMap { release($0) }
    }

    // MARK: Momentary

    private mutating func press(
        _ key: String, control: String, source: String, _ binding: RigBinding
    ) -> [RigAction] {
        var record = Owned(control: control, source: source)
        var actions: [RigAction] = []
        if let name = binding.modifierName {
            record.modifier = name
        } else if let macro = binding.macroID {
            record.macro = key
            actions.append(.startMacro(id: macro, owner: key))
        } else if let native = binding.native {
            actions.append(.native(native))
        }
        if let address = binding.midi {
            record.midi.append(address)
            midiHolds[address, default: 0] += 1
            if midiHolds[address] == 1 {
                actions.append(.midi(address, 127))
            }
        }
        owned[key] = record
        return actions
    }

    mutating func release(_ key: String) -> [RigAction] {
        guard let record = owned.removeValue(forKey: key) else { return [] }
        var actions: [RigAction] = []
        if let owner = record.macro {
            actions.append(.releaseMacro(owner: owner))
        }
        for address in record.midi {
            let left = (midiHolds[address] ?? 1) - 1
            if left <= 0 {
                midiHolds[address] = nil
                actions.append(.midi(address, 0))
            } else {
                midiHolds[address] = left
            }
        }
        return actions
    }

    // MARK: One-shot

    private func fire(_ owner: String, _ binding: RigBinding, kind: RigControlKind, value: Int) -> [RigAction] {
        var actions: [RigAction] = []
        // An absolute zero is a CC level, not a trigger for a native action or macro.
        if binding.modifierName == nil, kind != .absolute || value > 0 {
            if let macro = binding.macroID {
                actions.append(.startMacro(id: macro, owner: owner))
                actions.append(.releaseMacro(owner: owner))
            } else if let native = binding.native {
                actions.append(.native(native))
            }
        }
        if let address = binding.midi, let midi = RigBinding.parseMIDI(address) {
            if midi.isNote {
                if kind == .absolute, value <= 0 {
                    return actions
                }
                actions.append(.midi(address, 127))
                actions.append(.midi(address, 0))
            } else {
                let level = kind == .relative ? 64 + value : kind == .absolute ? value : 127
                actions.append(.midi(address, min(max(level, 0), 127)))
            }
        }
        return actions
    }
}
