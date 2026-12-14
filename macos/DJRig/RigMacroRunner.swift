import Foundation
import S8Views

/// A cancellable pending timer. `isCancelled` lets a late-firing timer notice it was cancelled.
final class RigCancellable: @unchecked Sendable {
    private let onCancel: (() -> Void)?
    private(set) var isCancelled = false

    init(onCancel: (() -> Void)? = nil) {
        self.onCancel = onCancel
    }

    func cancel() {
        isCancelled = true
        onCancel?()
    }
}

/// Runs `work` on the main actor after `delay` seconds unless cancelled first.
typealias RigSchedule = (TimeInterval, @escaping @MainActor @Sendable () -> Void) -> RigCancellable

func rigSystemSchedule(_ delay: TimeInterval, _ work: @escaping @MainActor @Sendable () -> Void) -> RigCancellable {
    let token = RigCancellable()
    DispatchQueue.main.asyncAfter(deadline: .now() + max(0, delay)) {
        Task { @MainActor in
            if !token.isCancelled {
                work()
            }
        }
    }
    return token
}

enum RigMacroOutcome: Equatable {
    case completed
    case cancelled
    case timedOut
    case failed(String)
}

/// Executes macros one step at a time on the main actor.
///
/// - Each control can run a given macro only once at a time; other controls can run it independently.
/// - Every delay, wait and the whole run are clamped (`RigMacroLimits`); an expired run aborts and releases
///   what it still holds.
/// - `hold` outputs belong to the owner (the triggering control) and are released by `release(owner:)`,
///   `cancel(owner:)`, `cancelAll()`, a timeout or a failure. If the owner is released before the hold step
///   runs, the step degrades to a tap so nothing stays on.
/// - Conditions are true only when confirmed; unknown state (nil) is never true.
@MainActor
final class RigMacroRunner {
    struct Origin {
        var side: PanelSide = .left
        var device = ""
        var source = ""
    }

    var send: ((String, Int) -> Void)?
    var native: ((String, Origin) -> Void)?
    var confirmedPlaying: ((Int) -> Bool?)?
    var context: ((Origin) -> RigContext?)?
    var onFinish: ((String) -> Void)?
    /// Macros available to `call` steps.
    var macros: [RigMacro] = []
    private(set) var outcomes: [String: RigMacroOutcome] = [:]

    private let schedule: RigSchedule
    private var runs: [Trigger: Run] = [:]
    private var outputs: [UUID: Output] = [:]
    /// Includes the dispatcher's aggregate direct hold and each independent macro claim.
    private var noteClaims: [String: Int] = [:]

    private struct Trigger: Hashable {
        let macroID: String
        let owner: String
    }

    private struct Frame {
        var steps: [RigMacroStep]
        var index = 0
        var isCall = false
    }

    private final class Run {
        let id = UUID()
        let trigger: Trigger
        let origin: Origin
        let macros: [RigMacro]
        var stack: [Frame]
        var step: RigCancellable?
        var deadline: RigCancellable?
        var waitLeft = 0.0
        var executed = 0
        var released = false

        init(macro: RigMacro, trigger: Trigger, origin: Origin, macros: [RigMacro]) {
            self.trigger = trigger
            self.origin = origin
            self.macros = macros
            stack = [Frame(steps: macro.steps)]
        }
    }

    private struct Output {
        let runID: UUID
        let owner: String
        let source: String
        let address: String
        let isNote: Bool
        /// A nil timer denotes a hold tied to the triggering control.
        let timer: RigCancellable?
    }

    init(schedule: @escaping RigSchedule = rigSystemSchedule) {
        self.schedule = schedule
    }

    var running: [String] {
        Set(runs.keys.map(\.macroID)).sorted()
    }

    func start(_ macro: RigMacro, owner: String, origin: Origin = Origin()) {
        let trigger = Trigger(macroID: macro.id, owner: owner)
        guard runs[trigger] == nil else { return }
        let run = Run(macro: macro, trigger: trigger, origin: origin, macros: macros)
        runs[trigger] = run
        run.deadline = schedule(macro.effectiveTimeout) { [weak self] in self?.end(run, .timedOut) }
        advance(run)
    }

    /// Release ends holds but leaves a running macro and its taps alone.
    func release(owner: String) {
        for run in runs.values where run.trigger.owner == owner {
            run.released = true
        }
        releaseOutputs { $0.owner == owner && $0.timer == nil }
    }

    func cancel(owner: String) {
        cancelRuns { $0.trigger.owner == owner }
        releaseOutputs { $0.owner == owner }
    }

    func cancel(source: String) {
        cancelRuns { $0.origin.source == source }
        releaseOutputs { $0.source == source }
    }

    func cancelAll() {
        cancelRuns { _ in true }
        releaseOutputs { _ in true }
    }

    private func cancelRuns(where matches: (Run) -> Bool) {
        for run in runs.values.filter(matches) {
            end(run, .cancelled)
        }
    }

    // MARK: Execution

    private func advance(_ run: Run) {
        while runs[run.trigger] === run {
            guard let step = nextStep(run) else {
                end(run, .completed)
                return
            }
            run.executed += 1
            if run.executed > RigMacroLimits.maxExecutedSteps {
                end(run, .failed("step budget"))
                return
            }
            if !perform(step, in: run) {
                return
            }
        }
    }

    private func nextStep(_ run: Run) -> RigMacroStep? {
        while let top = run.stack.last {
            if top.index < top.steps.count {
                run.stack[run.stack.count - 1].index += 1
                return top.steps[top.index]
            }
            run.stack.removeLast()
        }
        return nil
    }

    /// Returns false when the run is suspended on a timer or has ended.
    private func perform(_ step: RigMacroStep, in run: Run) -> Bool {
        switch step.kind {
        case .send:
            tap(step, in: run)
        case .hold:
            hold(step, in: run)
        case .native:
            if let target = step.target {
                native?(target, run.origin)
            }
        case .delay:
            let seconds = RigMacroLimits.clamp(step.seconds, 0 ... RigMacroLimits.maxDelay, default: 0)
            run.step = schedule(seconds) { [weak self] in self?.resume(run) }
            return false
        case .wait:
            guard let condition = step.condition, !isTrue(condition, in: run) else { return true }
            run.waitLeft = RigMacroLimits.clamp(
                step.seconds, RigMacroLimits.minWait ... RigMacroLimits.maxWait, default: RigMacroLimits.defaultWait
            )
            poll(run, condition)
            return false
        case .branch:
            let taken = (step.condition.map { isTrue($0, in: run) } ?? false) ? step.then : step.otherwise
            if let taken, !taken.isEmpty {
                run.stack.append(Frame(steps: taken))
            }
        case .call:
            return enter(step, in: run)
        }
        return true
    }

    private func enter(_ step: RigMacroStep, in run: Run) -> Bool {
        guard run.stack.filter(\.isCall).count < RigMacroLimits.maxCallDepth else {
            end(run, .failed("call depth"))
            return false
        }
        guard let target = run.macros.first(where: { $0.id == step.target }) else {
            end(run, .failed("unknown macro \(step.target ?? "")"))
            return false
        }
        run.stack.append(Frame(steps: target.steps, isCall: true))
        return true
    }

    private func resume(_ run: Run) {
        guard runs[run.trigger] === run else { return }
        run.step = nil
        advance(run)
    }

    private func poll(_ run: Run, _ condition: RigCondition) {
        let slice = min(RigMacroLimits.pollInterval, run.waitLeft)
        run.step = schedule(slice) { [weak self] in
            guard let self, runs[run.trigger] === run else { return }
            run.waitLeft -= slice
            if isTrue(condition, in: run) {
                resume(run)
            } else if run.waitLeft <= 0.000_1 {
                end(run, .timedOut)
            } else {
                poll(run, condition)
            }
        }
    }

    private func end(_ run: Run, _ outcome: RigMacroOutcome) {
        guard runs[run.trigger] === run else { return }
        run.step?.cancel()
        run.deadline?.cancel()
        runs[run.trigger] = nil
        if outcome != .completed {
            releaseOutputs { $0.runID == run.id }
        }
        outcomes[run.trigger.macroID] = outcome
        onFinish?(run.trigger.macroID)
    }

    // MARK: Conditions

    private func isTrue(_ condition: RigCondition, in run: Run) -> Bool {
        switch condition.fact {
        case .playing: Int(condition.value).flatMap { confirmedPlaying?($0) } == true
        case .paused: Int(condition.value).flatMap { confirmedPlaying?($0) } == false
        case .page: context?(run.origin)?.page == condition.value
        case .workspace: context?(run.origin)?.workspace == condition.value
        case .profile: context?(run.origin)?.profile == condition.value
        }
    }
}

extension RigMacroRunner {
    /// The dispatcher already collapses direct momentary ownership. One-shot notes never release that claim.
    func sendDirect(_ address: String, value: Int, momentary: Bool = true) {
        guard RigBinding.parseMIDI(address)?.isNote == true else {
            send?(address, value)
            return
        }
        if value > 0 {
            acquireNote(address, value: value)
            if !momentary {
                releaseNote(address)
            }
        } else if momentary {
            releaseNote(address)
        }
    }

    private func tap(_ step: RigMacroStep, in run: Run) {
        guard let address = step.target, let midi = RigBinding.parseMIDI(address) else { return }
        let value = step.value ?? 127
        guard midi.isNote, value > 0 else {
            if !midi.isNote || noteClaims[address] == nil {
                send?(address, value)
            }
            return
        }
        let length = RigMacroLimits.clamp(
            step.seconds, 0 ... RigMacroLimits.maxHold, default: RigMacroLimits.defaultHold
        )
        let id = UUID()
        let timer = schedule(length) { [weak self] in self?.releaseOutput(id, cancelTimer: false) }
        trackOutput(id, address: address, isNote: true, timer: timer, in: run)
        acquireNote(address, value: value)
    }

    private func hold(_ step: RigMacroStep, in run: Run) {
        guard let address = step.target, let midi = RigBinding.parseMIDI(address) else { return }
        let value = step.value ?? 127
        if run.released || (midi.isNote && value <= 0) {
            tap(step, in: run)
            return
        }
        if outputs.values.contains(where: {
            $0.address == address && $0.timer == nil && (!midi.isNote || $0.runID == run.id)
        }) {
            return
        }
        trackOutput(UUID(), address: address, isNote: midi.isNote, timer: nil, in: run)
        if midi.isNote {
            acquireNote(address, value: value)
        } else {
            send?(address, value)
        }
    }

    private func trackOutput(
        _ id: UUID, address: String, isNote: Bool, timer: RigCancellable?, in run: Run
    ) {
        outputs[id] = Output(
            runID: run.id, owner: run.trigger.owner, source: run.origin.source,
            address: address, isNote: isNote, timer: timer
        )
    }

    private func releaseOutputs(where matches: (Output) -> Bool) {
        let releasing = outputs.compactMap { id, output -> (UUID, String)? in
            matches(output) ? (id, output.address) : nil
        }.sorted { $0.1 < $1.1 }
        for (id, _) in releasing {
            releaseOutput(id)
        }
    }

    private func releaseOutput(_ id: UUID, cancelTimer: Bool = true) {
        guard let output = outputs.removeValue(forKey: id) else { return }
        if cancelTimer {
            output.timer?.cancel()
        }
        if output.isNote {
            releaseNote(output.address)
        } else {
            send?(output.address, 0)
        }
    }

    private func acquireNote(_ address: String, value: Int) {
        let previous = noteClaims[address, default: 0]
        noteClaims[address] = previous + 1
        if previous == 0 {
            send?(address, value)
        }
    }

    private func releaseNote(_ address: String) {
        guard let count = noteClaims[address] else { return }
        if count == 1 {
            noteClaims[address] = nil
            send?(address, 0)
        } else {
            noteClaims[address] = count - 1
        }
    }
}
