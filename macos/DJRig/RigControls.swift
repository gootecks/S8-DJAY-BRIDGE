import Combine
import Foundation
import S8Views

/// The active show's assignments that control routing reads.
struct RigControlsConfig {
    var bindings: [RigBinding] = []
    var macros: [RigMacro] = []
    var workspace = ""
    var profile = ""
}

/// Routes verified bridge events and the user-selected external MIDI input through the active show's bindings.
///
/// Unbound native events fall through to `RigWorkspace.handle`, so the conventional behavior is unchanged.
/// Unbound MIDI is ignored. Nothing here intercepts the protected S8 MIDI; the only inputs are the native
/// event stream and `RigPreflightMonitor.onRoleInput`. Outputs go to the isolated DJ Rig virtual port via
/// `RigPreflightMonitor.send`, never to hardware.
@MainActor
final class RigControls: ObservableObject {
    @Published private(set) var learning = false
    /// Modifier names currently held, from the explicit `modifier:NAME` bindings.
    @Published private(set) var modifiers: Set<String> = []

    /// Confirmed play state for a deck; nil when stale, inferred or unknown. Conditions never guess.
    var confirmedPlaying: ((Int) -> Bool?)?

    /// Where MIDI goes. Nil sends through the attached monitor's isolated virtual port.
    var output: ((String, Int) -> Void)?

    let runner: RigMacroRunner
    private var dispatcher = RigDispatcher()
    private weak var workspace: RigWorkspace?
    /// The effective (resolved) active show's assignments, read afresh for every event. Set by `attach`; never a
    /// staged preview.
    var active: () -> RigControlsConfig = { RigControlsConfig() }
    private weak var preflight: RigPreflightMonitor?
    private var lockObservation: AnyCancellable?
    private var onCapture: ((String) -> Void)?
    /// Releases of captured presses, dropped so a Learn press never half-dispatches.
    private var swallowed: Set<String> = []
    private var accepting = true
    /// Panel for page-scoped MIDI, which has no physical side. Macro starts pin the selected side.
    private var lastSide: PanelSide = .left

    init(schedule: @escaping RigSchedule = rigSystemSchedule) {
        runner = RigMacroRunner(schedule: schedule)
        runner.confirmedPlaying = { [weak self] deck in self?.confirmedPlaying?(deck) }
        runner.send = { [weak self] address, value in self?.emit(address, value) }
        runner.native = { [weak self] name, origin in
            guard let self, name != RigBinding.pageParameter else { return }
            RigControls.run(name, on: origin.side, workspace: workspace)
        }
        runner.context = { [weak self] origin in
            guard let self else { return nil }
            return context(side: origin.side, device: origin.device, config: active())
        }
    }

    /// Routes to `workspace` only: no show, no external input, output through `output`.
    func attach(workspace: RigWorkspace) {
        self.workspace = workspace
        accepting = true
    }

    func attach(workspace: RigWorkspace, shows: RigShows, preflight: RigPreflightMonitor) {
        attach(workspace: workspace)
        active = { [weak shows] in
            shows.map { shows -> RigControlsConfig in
                let show = shows.resolved
                return RigControlsConfig(
                    bindings: show.bindings, macros: show.macros, workspace: show.workspace, profile: show.profile
                )
            } ?? RigControlsConfig()
        }
        self.preflight = preflight
        lockObservation = preflight.$locked.sink { [weak self] locked in
            guard locked, let self else { return }
            swallowed.removeAll()
            cancelLearn()
        }
        preflight.onRoleInput = { [weak self] role, address, value in
            self?.handleMIDI(address, value: value, role: role)
        }
        preflight.onDeparture = { [weak self] role in self?.depart(role) }
    }

    /// Re-enables input after `cancel()`, for a restart that does not re-attach.
    func resume() {
        accepting = true
    }

    // MARK: Input

    /// One bridge line. Unbound events reach the workspace exactly once; bound events never do.
    func handle(_ line: String) {
        guard accepting, let input = RigControlInput(line: line) else { return }
        if input.control.hasSuffix(".browse") || input.control.hasSuffix(".press") {
            // Drop events from the djay-owned knob before Learn or bindings can see them.
            guard let side = input.side, workspace?.browseRoute.owns(side) == true else { return }
        }
        route(input)
    }

    func handleMIDI(_ address: String, value: Int, role: RigEndpointRole) {
        guard accepting, let input = RigControlInput(address: address, value: value, role: role) else { return }
        route(input)
    }

    /// The equipment behind `role` went away: frees only its holds and macros, leaving every other control alone.
    func depart(_ role: RigEndpointRole) {
        releaseInput(from: role.rawValue)
    }

    /// A bridge restart has no matching release edges for anything the previous bridge held.
    func bridgeDidStop() {
        releaseInput(from: "native")
        workspace?.resetBridgeControls()
    }

    private func releaseInput(from source: String) {
        swallowed = swallowed.filter { !$0.hasPrefix("\(source)|") }
        runner.cancel(source: source)
        releaseDirect(dispatcher.releaseAll(source: source))
        modifiers = dispatcher.modifiers
    }

    private func route(_ input: RigControlInput) {
        let key = RigDispatcher.key(input.control, source: input.owner)
        let held = dispatcher.isHeld(input.control, source: input.owner)
        if !input.isRelative {
            if input.isPress {
                // A press already captured by Learn is a duplicate until its release arrives.
                if swallowed.contains(key) {
                    return
                }
            } else if swallowed.remove(key) != nil, !held {
                // Only the capture's own release is swallowed; a real hold's release always dispatches.
                return
            }
        }
        // A press of an already held control is a duplicate down, never a capture.
        if onCapture != nil, preflight?.locked != true, input.isPress, !input.control.hasSuffix(".deck"), !held {
            capture(input, key: key)
            return
        }
        // Selector reports always reach the workspace: it follows the physical deck even when overridden.
        if input.control.hasSuffix(".deck") {
            passThrough(input)
        }
        if let side = input.side {
            lastSide = side
        }
        let origin = RigMacroRunner.Origin(side: input.side ?? lastSide, device: input.device, source: input.owner)
        let config = active()
        let context = context(side: origin.side, device: origin.device, config: config)
        let bound = RigResolver.resolve(control: input.control, context: context, bindings: config.bindings) != nil
        guard bound || held else {
            if !input.control.hasSuffix(".deck") {
                passThrough(input)
            }
            return
        }
        let actions = dispatcher.handle(control: input.control, value: input.value, context: context,
                                        bindings: config.bindings, source: input.owner)
        modifiers = dispatcher.modifiers
        for action in actions {
            perform(action, input: input, origin: origin, macros: config.macros)
        }
    }

    private func passThrough(_ input: RigControlInput) {
        if let line = input.line {
            workspace?.handle(line)
        }
    }

    private func context(side: PanelSide, device: String, config: RigControlsConfig) -> RigContext {
        RigContext(
            modifiers: dispatcher.modifiers, page: workspace?.page(side).rawValue ?? "",
            workspace: config.workspace, profile: config.profile, device: device
        )
    }

    // MARK: Learn

    /// Single shot: the next native or external press is delivered as a canonical control string and
    /// consumed. Refused while the performance configuration is locked.
    func beginLearn(_ onCapture: @escaping (String) -> Void) {
        guard preflight?.locked != true else { return }
        self.onCapture = onCapture
        learning = true
    }

    func cancelLearn() {
        onCapture = nil
        learning = false
    }

    private func capture(_ input: RigControlInput, key: String) {
        let handler = onCapture
        cancelLearn()
        if !input.isRelative {
            swallowed.insert(key)
        }
        handler?(input.control)
    }

    private func emit(_ address: String, _ value: Int) {
        if let output {
            output(address, value)
        } else {
            preflight?.send(address, value: value)
        }
    }

    // MARK: Actions

    private func perform(
        _ action: RigAction, input: RigControlInput, origin: RigMacroRunner.Origin, macros: [RigMacro]
    ) {
        switch action {
        case let .midi(address, value):
            runner.sendDirect(address, value: value, momentary: RigBinding.kind(of: input.control) == .momentary)
        case let .native(name):
            guard name != RigBinding.pageParameter || RigBinding.supportsPageParameter(on: input.control) else {
                return
            }
            // MIDI has no panel: a page action applies to both.
            let delta = input.isRelative ? input.value : 1
            for target in input.side.map({ [$0] }) ?? [.left, .right] {
                RigControls.run(name, delta: delta, on: target, workspace: workspace)
            }
        case let .startMacro(id, owner):
            if let macro = macros.first(where: { $0.id == id }) {
                runner.macros = macros
                runner.start(macro, owner: owner, origin: origin)
            }
        case let .releaseMacro(owner):
            runner.release(owner: owner)
        }
    }

    // MARK: Stop

    /// Cancels pending macro steps, releases everything held and ends Learn. Safe to repeat.
    func cancel() {
        accepting = false
        cancelLearn()
        runner.cancelAll()
        releaseDirect(dispatcher.releaseAll())
        swallowed = []
        modifiers = []
    }

    private func releaseDirect(_ actions: [RigAction]) {
        for case let .midi(address, value) in actions {
            runner.sendDirect(address, value: value)
        }
    }
}
