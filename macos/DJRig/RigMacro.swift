import Foundation

/// Bounds applied when a macro runs. Out-of-range or negative values are clamped, never trusted.
enum RigMacroLimits {
    static let maxDelay = 10.0
    static let maxHold = 2.0
    static let defaultHold = 0.05
    static let minWait = 0.05
    static let maxWait = 30.0
    static let defaultWait = 5.0
    static let minTimeout = 0.1
    static let maxTimeout = 60.0
    static let defaultTimeout = 15.0
    static let pollInterval = 0.05
    static let maxSteps = 64
    static let maxNesting = 8
    /// Executed steps per invocation, child calls included.
    static let maxExecutedSteps = 256
    static let maxCallDepth = 4

    static func clamp(_ value: Double?, _ range: ClosedRange<Double>, default fallback: Double) -> Double {
        guard let value, value.isFinite else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

enum RigStepKind: String, Codable {
    /// Sends the MIDI target once; a note goes on then off after `seconds` (the tap length).
    case send
    /// Sends the MIDI target and keeps it on until the triggering control is released or the macro is cancelled.
    case hold
    /// Performs a fixed native action.
    case native
    /// Waits `seconds`.
    case delay
    /// Continues only once the condition is confirmed true; aborts the macro after `seconds`.
    case wait
    /// Runs `then` when the condition is confirmed true, otherwise `otherwise`. Unknown is not true.
    case branch
    /// Runs another macro inline (`target` is its id).
    case call
}

enum RigFact: String, Codable {
    /// Deck N is confirmed playing.
    case playing
    /// Deck N is confirmed not playing.
    case paused
    case page
    case workspace
    case profile
}

struct RigCondition: Codable, Equatable {
    var fact: RigFact
    var value: String

    func validate() throws {
        switch fact {
        case .playing, .paused:
            guard let deck = Int(value), (1 ... 4).contains(deck) else {
                throw RigBindingError.invalidMacro("deck “\(value)” is not 1-4")
            }
        case .page, .workspace, .profile:
            guard RigBinding.isValidName(value, max: 64) else {
                throw RigBindingError.invalidMacro("condition value “\(value)”")
            }
        }
    }
}

struct RigMacroStep: Codable, Equatable {
    var kind: RigStepKind
    var target: String?
    var value: Int?
    var seconds: Double?
    var condition: RigCondition?
    var then: [RigMacroStep]?
    var otherwise: [RigMacroStep]?

    static func send(_ midi: String, value: Int = 127, tap: Double? = nil) -> RigMacroStep {
        RigMacroStep(kind: .send, target: midi, value: value, seconds: tap)
    }

    static func hold(_ midi: String, value: Int = 127) -> RigMacroStep {
        RigMacroStep(kind: .hold, target: midi, value: value)
    }

    static func native(_ action: String) -> RigMacroStep {
        RigMacroStep(kind: .native, target: action)
    }

    static func delay(_ seconds: Double) -> RigMacroStep {
        RigMacroStep(kind: .delay, seconds: seconds)
    }

    static func wait(_ condition: RigCondition, timeout: Double? = nil) -> RigMacroStep {
        RigMacroStep(kind: .wait, seconds: timeout, condition: condition)
    }

    static func branch(
        _ condition: RigCondition, then: [RigMacroStep], otherwise: [RigMacroStep] = []
    ) -> RigMacroStep {
        RigMacroStep(kind: .branch, condition: condition, then: then, otherwise: otherwise)
    }

    static func call(_ macro: String) -> RigMacroStep {
        RigMacroStep(kind: .call, target: macro)
    }

    /// This step plus every nested step.
    var stepCount: Int {
        let nested = (then ?? []) + (otherwise ?? [])
        return 1 + nested.reduce(0) { $0 + $1.stepCount }
    }

    var calledMacroIDs: [String] {
        (kind == .call ? [target ?? ""] : []) + (then ?? []).flatMap(\.calledMacroIDs)
            + (otherwise ?? []).flatMap(\.calledMacroIDs)
    }

    func validate(depth: Int) throws {
        try validateScalars(depth: depth)
        switch kind {
        case .send, .hold:
            guard let target, RigBinding.isValidMIDI(target) else {
                throw RigBindingError.invalidMIDI(target ?? "")
            }
        case .native:
            try validateNativeTarget()
        case .delay:
            break
        case .wait:
            guard let condition else { throw RigBindingError.invalidMacro("wait needs a condition") }
            try condition.validate()
        case .branch:
            try validateBranch(depth: depth)
        case .call:
            guard let target, RigBinding.isValidName(target, max: 64) else {
                throw RigBindingError.unknownMacro(target ?? "")
            }
        }
    }

    private func validateScalars(depth: Int) throws {
        guard depth <= RigMacroLimits.maxNesting else { throw RigBindingError.invalidMacro("nested too deeply") }
        if let seconds, !seconds.isFinite {
            throw RigBindingError.invalidMacro("non-finite time")
        }
        if let value, !(0 ... 127).contains(value) {
            throw RigBindingError.invalidMacro("value \(value) is not 0-127")
        }
    }

    private func validateNativeTarget() throws {
        guard let target, RigBinding.nativeActions.contains(target) else {
            throw RigBindingError.invalidNative(target ?? "")
        }
        if target == RigBinding.pageParameter {
            throw RigBindingError.invalidMacro("pageParameter requires an under-screen encoder detent")
        }
    }

    private func validateBranch(depth: Int) throws {
        guard let condition else { throw RigBindingError.invalidMacro("branch needs a condition") }
        try condition.validate()
        let nested = (then ?? []) + (otherwise ?? [])
        guard !nested.isEmpty else { throw RigBindingError.invalidMacro("branch has no steps") }
        for step in nested {
            try step.validate(depth: depth + 1)
        }
    }
}

struct RigMacro: Codable, Equatable, Identifiable {
    var id: String
    var steps: [RigMacroStep]
    /// Whole-run limit in seconds, clamped to `RigMacroLimits`.
    var timeout: Double?

    init(id: String, steps: [RigMacroStep], timeout: Double? = nil) {
        self.id = id
        self.steps = steps
        self.timeout = timeout
    }

    var effectiveTimeout: Double {
        RigMacroLimits.clamp(
            timeout, RigMacroLimits.minTimeout ... RigMacroLimits.maxTimeout, default: RigMacroLimits.defaultTimeout
        )
    }

    var calledMacroIDs: [String] {
        steps.flatMap(\.calledMacroIDs)
    }

    func validate() throws {
        guard RigBinding.isValidName(id, max: 64) else { throw RigBindingError.invalidID(id) }
        guard !steps.isEmpty else { throw RigBindingError.invalidMacro("“\(id)” has no steps") }
        guard steps.reduce(0, { $0 + $1.stepCount }) <= RigMacroLimits.maxSteps else {
            throw RigBindingError.invalidMacro("“\(id)” has more than \(RigMacroLimits.maxSteps) steps")
        }
        if let timeout, !timeout.isFinite {
            throw RigBindingError.invalidMacro("non-finite timeout")
        }
        for step in steps {
            try step.validate(depth: 1)
        }
    }
}
