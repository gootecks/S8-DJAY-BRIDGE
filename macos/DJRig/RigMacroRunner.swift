import Foundation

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
/// - A macro id runs at most once at a time: a second `start` while running is ignored.
/// - Every delay, wait and the whole run are clamped (`RigMacroLimits`); an expired run aborts and releases
///   what it still holds.
/// - `hold` outputs belong to the owner (the triggering control) and are released by `release(owner:)`,
///   `cancel(owner:)`, `cancelAll()`, a timeout or a failure. If the owner is released before the hold step
///   runs, the step degrades to a tap so nothing stays on.
/// - Conditions are true only when confirmed; unknown state (nil) is never true.
@MainActor
final class RigMacroRunner {
    var send: ((String, Int) -> Void)?
    var native: ((String) -> Void)?
    var confirmedPlaying: ((Int) -> Bool?)?
    var context: (() -> RigContext)?
    var onFinish: ((String) -> Void)?
    /// Macros available to `call` steps.
    var macros: [RigMacro] = []
    private(set) var outcomes: [String: RigMacroOutcome] = [:]

    private let schedule: RigSchedule
    private var runs: [String: Run] = [:]
    /// Address -> owner of a note/cc kept on by a `hold` step.
    private var holds: [String: String] = [:]
    private var taps: [String: Tap] = [:]
    private var releasedOwners = Set<String>()

    private struct Frame {
        var steps: [RigMacroStep]
        var index = 0
        var isCall = false
    }

    private final class Run {
        let macro: RigMacro
        let owner: String
        var stack: [Frame]
        var step: RigCancellable?
        var deadline: RigCancellable?
        var waitLeft = 0.0
        var executed = 0

        init(macro: RigMacro, owner: String) {
            self.macro = macro
            self.owner = owner
            stack = [Frame(steps: macro.steps)]
        }
    }

    private struct Tap {
        let owner: String
        let token: RigCancellable
    }

    init(schedule: @escaping RigSchedule = rigSystemSchedule) {
        self.schedule = schedule
    }

    var running: [String] {
        runs.keys.sorted()
    }

    func start(_ macro: RigMacro, owner: String) {
        guard runs[macro.id] == nil else { return }
        releasedOwners.remove(owner)
        let run = Run(macro: macro, owner: owner)
        runs[macro.id] = run
        run.deadline = schedule(macro.effectiveTimeout) { [weak self] in self?.end(run, .timedOut) }
        advance(run)
    }

    /// The owner let go: everything it holds goes off. A macro still running continues.
    func release(owner: String) {
        if runs.values.contains(where: { $0.owner == owner }) {
            releasedOwners.insert(owner)
        }
        releaseHolds(of: owner)
    }

    func cancel(owner: String) {
        for run in runs.values.filter({ $0.owner == owner }) {
            end(run, .cancelled)
        }
        releaseOutputs(of: owner)
    }

    func cancelAll() {
        for run in runs.values {
            end(run, .cancelled)
        }
        let owners = Set(holds.values).union(taps.values.map(\.owner))
        for owner in owners.sorted() {
            releaseOutputs(of: owner)
        }
    }

    // MARK: Execution

    private func advance(_ run: Run) {
        while runs[run.macro.id] === run {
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
            tap(step, owner: run.owner)
        case .hold:
            hold(step, owner: run.owner)
        case .native:
            if let target = step.target {
                native?(target)
            }
        case .delay:
            let seconds = RigMacroLimits.clamp(step.seconds, 0 ... RigMacroLimits.maxDelay, default: 0)
            run.step = schedule(seconds) { [weak self] in self?.resume(run) }
            return false
        case .wait:
            guard let condition = step.condition, !isTrue(condition) else { return true }
            run.waitLeft = RigMacroLimits.clamp(
                step.seconds, RigMacroLimits.minWait ... RigMacroLimits.maxWait, default: RigMacroLimits.defaultWait
            )
            poll(run, condition)
            return false
        case .branch:
            let taken = (step.condition.map(isTrue) ?? false) ? step.then : step.otherwise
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
        guard let target = macros.first(where: { $0.id == step.target }) else {
            end(run, .failed("unknown macro \(step.target ?? "")"))
            return false
        }
        run.stack.append(Frame(steps: target.steps, isCall: true))
        return true
    }

    private func resume(_ run: Run) {
        guard runs[run.macro.id] === run else { return }
        run.step = nil
        advance(run)
    }

    private func poll(_ run: Run, _ condition: RigCondition) {
        let slice = min(RigMacroLimits.pollInterval, run.waitLeft)
        run.step = schedule(slice) { [weak self] in
            guard let self, runs[run.macro.id] === run else { return }
            run.waitLeft -= slice
            if isTrue(condition) {
                resume(run)
            } else if run.waitLeft <= 0.000_1 {
                end(run, .timedOut)
            } else {
                poll(run, condition)
            }
        }
    }

    private func end(_ run: Run, _ outcome: RigMacroOutcome) {
        guard runs[run.macro.id] === run else { return }
        run.step?.cancel()
        run.deadline?.cancel()
        runs[run.macro.id] = nil
        releasedOwners.remove(run.owner)
        if outcome != .completed {
            releaseOutputs(of: run.owner)
        }
        outcomes[run.macro.id] = outcome
        onFinish?(run.macro.id)
    }

    // MARK: Conditions

    private func isTrue(_ condition: RigCondition) -> Bool {
        switch condition.fact {
        case .playing: Int(condition.value).flatMap { confirmedPlaying?($0) } == true
        case .paused: Int(condition.value).flatMap { confirmedPlaying?($0) } == false
        case .page: context?().page == condition.value
        case .workspace: context?().workspace == condition.value
        case .profile: context?().profile == condition.value
        }
    }

    // MARK: Output

    /// A note goes on and off after the tap length; a cc is sent once.
    private func tap(_ step: RigMacroStep, owner: String = "") {
        guard let address = step.target, let midi = RigBinding.parseMIDI(address) else { return }
        let value = step.value ?? 127
        guard midi.isNote, value > 0 else {
            send?(address, value)
            return
        }
        guard holds[address] == nil else { return }
        if let pending = taps.removeValue(forKey: address) {
            pending.token.cancel()
            send?(address, 0)
        }
        send?(address, value)
        let length = RigMacroLimits.clamp(
            step.seconds, 0 ... RigMacroLimits.maxHold, default: RigMacroLimits.defaultHold
        )
        let token = schedule(length) { [weak self] in
            self?.taps[address] = nil
            self?.send?(address, 0)
        }
        taps[address] = Tap(owner: owner, token: token)
    }

    private func hold(_ step: RigMacroStep, owner: String) {
        guard let address = step.target, RigBinding.parseMIDI(address) != nil else { return }
        guard !releasedOwners.contains(owner) else {
            tap(step, owner: owner)
            return
        }
        guard holds[address] == nil else { return }
        if let pending = taps.removeValue(forKey: address) {
            pending.token.cancel()
            send?(address, 0)
        }
        send?(address, step.value ?? 127)
        holds[address] = owner
    }

    private func releaseHolds(of owner: String) {
        for address in holds.filter({ $0.value == owner }).keys.sorted() {
            holds[address] = nil
            send?(address, 0)
        }
    }

    private func releaseOutputs(of owner: String) {
        releaseHolds(of: owner)
        for address in taps.filter({ $0.value.owner == owner }).keys.sorted() {
            taps[address]?.token.cancel()
            taps[address] = nil
            send?(address, 0)
        }
    }
}
