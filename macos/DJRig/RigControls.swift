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

    /// Protected mixer action. Neither MIDI, user bindings, nor Learn can invoke or consume it.
    var requestMixTag: (() -> Void)?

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
    private var onCapture: ((RigControlInput) -> Void)?
    /// Presses outside the dispatcher keep their original route, even if the press itself changed pages.
    private enum Bypass { case learn, unbound }
    private var bypassed: [String: Bypass] = [:]
    private var accepting = true
    /// Panel for page-scoped MIDI, which has no physical side. Macro starts pin the selected side.
    private(set) var lastSide: PanelSide = .left
    private var listEncoder = RigListEncoder()
    private var listPageObservations: [AnyCancellable] = []
    private let uptime: () -> TimeInterval
    private static let audienceControls: [(String, RigAudienceStatus.Overrides)] = [
        ("button.2", .arm), ("button.3", .cut),
        ("encoder.1", .visual), ("encoder.2", .countdown), ("encoder.3", .nowPlaying)
    ]

    init(
        schedule: @escaping RigSchedule = rigSystemSchedule,
        uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.uptime = uptime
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
        self.workspace?.audienceControlOverrides = nil
        self.workspace = workspace
        workspace.audienceControlOverrides = { [weak self] side, page in
            self?.audienceOverrides(on: side, page: page) ?? []
        }
        listEncoder = RigListEncoder()
        listPageObservations = [workspace.left, workspace.right].map { browser in
            browser.$focusPage.dropFirst().sink { [weak self] _ in self?.listEncoder = RigListEncoder() }
        }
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
            if locked {
                self?.cancelLearn()
            }
        }
        preflight.onRoleInput = { [weak self] role, address, value in
            self?.handleMIDI(address, value: value, role: role)
        }
        preflight.onDeparture = { [weak self] role in self?.depart(role) }
    }
}

extension RigControls {
    /// Never synthesize releases or strand a held note behind the input gate.
    func pauseInputIfIdle() -> Bool {
        guard accepting, bypassed.isEmpty, dispatcher.heldControls.isEmpty else { return false }
        accepting = false
        listEncoder = RigListEncoder()
        workspace?.resetAudienceEncoders()
        return true
    }

    /// Re-enables input after `cancel()`, for a restart that does not re-attach.
    func resume() {
        accepting = true
    }

    // MARK: Input

    /// One bridge line. Unbound events reach the workspace exactly once; bound events never do.
    func handle(_ line: String) {
        guard accepting, let input = RigControlInput(line: line) else { return }
        if input.control == RigControlInput.mixTag {
            requestMixTag?()
            return
        }
        if let context = listEncoder.context, context.control != input.control {
            listEncoder = RigListEncoder()
        }
        if input.control.hasSuffix(".browse") || (input.control.hasSuffix(".press") && input.isPress) {
            // Never take a new action from djay's knob. An outstanding release still belongs to its press.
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
        listEncoder = RigListEncoder()
        releaseInput(from: "native")
        workspace?.resetBridgeControls()
    }

    private func releaseInput(from source: String) {
        bypassed = bypassed.filter { !$0.key.hasPrefix("\(source)|") }
        runner.cancel(source: source)
        releaseDirect(dispatcher.releaseAll(source: source))
        syncModifiers()
    }

    private func syncModifiers() {
        let current = dispatcher.modifiers
        if current != modifiers {
            workspace?.resetAudienceEncoders()
        }
        modifiers = current
    }

    private func route(_ input: RigControlInput) {
        let kind = RigBinding.kind(of: input.control)
        if kind == .momentary {
            let key = RigDispatcher.key(input.control, source: input.owner)
            if !input.isPress {
                release(input, key: key)
                return
            }
            guard bypassed[key] == nil, !dispatcher.isHeld(input.control, source: input.owner) else { return }
        } else if kind != .absolute, input.value == 0 {
            return
        }
        if onCapture != nil, preflight?.locked != true, input.isPress, kind != .discrete {
            capture(input, momentary: kind == .momentary)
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
        let binding = RigResolver.resolve(control: input.control, context: context, bindings: config.bindings)
        let rows = input.screenEncoder.flatMap { listEncoderRows(input, slot: $0, binding: binding, context: context) }
        guard binding != nil else {
            if kind == .momentary {
                bypassed[RigDispatcher.key(input.control, source: input.owner)] = .unbound
            }
            routeUnbound(input, rows: rows, context: context)
            return
        }
        resetBoundAudienceEncoder(input, context: context)
        let actions = dispatcher.handle(control: input.control, value: input.value, context: context,
                                        bindings: config.bindings, source: input.owner)
        syncModifiers()
        for action in actions {
            perform(action, input: input, origin: origin, macros: config.macros, listRows: rows)
        }
    }

    private func resetBoundAudienceEncoder(_ input: RigControlInput, context: RigContext) {
        guard context.page == RigPage.audience.rawValue, let side = input.side,
              let slot = input.screenEncoder, (1 ... 3).contains(slot)
        else { return }
        workspace?.resetAudienceEncoders(on: side, encoder: slot)
    }

    /// A release never selects a panel, starts Learn or resolves the current page's assignment.
    private func release(_ input: RigControlInput, key: String) {
        if let route = bypassed.removeValue(forKey: key) {
            if route == .unbound {
                passThrough(input)
            }
            return
        }
        guard dispatcher.isHeld(input.control, source: input.owner) else { return }
        let actions = dispatcher.release(key)
        syncModifiers()
        let origin = RigMacroRunner.Origin(side: input.side ?? lastSide, device: input.device, source: input.owner)
        for action in actions {
            perform(action, input: input, origin: origin, macros: [], listRows: nil)
        }
    }

    private func routeUnbound(_ input: RigControlInput, rows: Int?, context: RigContext) {
        if let rows, let side = input.side, let workspace {
            workspace.browser(side).move(rows, on: workspace.page(side))
        } else if input.screenEncoder != nil, input.side != nil {
            guard context.page == RigPage.audience.rawValue, let line = input.line else { return }
            workspace?.handle(line, at: uptime(), audienceContext: context)
        } else if !input.control.hasSuffix(".deck") {
            passThrough(input)
        }
    }

    private func passThrough(_ input: RigControlInput) {
        if let line = input.line {
            workspace?.handle(line)
        }
    }

    private func context(
        side: PanelSide, device: String, config: RigControlsConfig, page: RigPage? = nil
    ) -> RigContext {
        RigContext(
            modifiers: dispatcher.modifiers, page: (page ?? workspace?.page(side))?.rawValue ?? "",
            workspace: config.workspace, profile: config.profile, device: device
        )
    }

    /// Publish applicability only; binding names and actions never enter the panel input.
    private func audienceOverrides(on side: PanelSide, page: RigPage) -> RigAudienceStatus.Overrides {
        let config = active()
        guard !config.bindings.isEmpty else { return [] }
        let context = context(side: side, device: "s8", config: config, page: page)
        let prefix = side.workspaceName
        var overrides: RigAudienceStatus.Overrides = []
        for (suffix, slot) in Self.audienceControls where RigResolver.resolve(
            control: "\(prefix).\(suffix)", context: context, bindings: config.bindings
        ) != nil {
            overrides.insert(slot)
        }
        return overrides
    }

    /// Only a screen encoder's list action uses the reduced step rate. Other actions keep the original input.
    private func listEncoderRows(
        _ input: RigControlInput, slot: Int, binding: RigBinding?, context: RigContext
    ) -> Int? {
        guard let side = input.side, let workspace, let page = RigPage(rawValue: context.page), page.showsList,
              binding.map({ $0.native == "move" || $0.native == RigBinding.pageParameter }) ?? (slot == 1)
        else {
            listEncoder = RigListEncoder()
            return nil
        }
        let scope = RigListEncoder.Context(
            control: input.control, route: context, binding: binding, deck: workspace.deck(side),
            source: page == .browser ? workspace.browser(side).source : nil
        )
        return listEncoder.add(input.value, side: side, slot: slot, context: scope, at: uptime())
    }

    // MARK: Learn

    /// Consume the next press or turn, keeping its equipment role for assignment resolution.
    func beginLearn(_ onCapture: @escaping (RigControlInput) -> Void) {
        guard accepting, preflight?.locked != true else { return }
        listEncoder = RigListEncoder()
        workspace?.resetAudienceEncoders()
        self.onCapture = onCapture
        learning = true
    }

    func cancelLearn() {
        listEncoder = RigListEncoder()
        workspace?.resetAudienceEncoders()
        onCapture = nil
        learning = false
    }

    private func capture(_ input: RigControlInput, momentary: Bool) {
        let handler = onCapture
        cancelLearn()
        if momentary {
            bypassed[RigDispatcher.key(input.control, source: input.owner)] = .learn
        }
        handler?(input)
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
        _ action: RigAction, input: RigControlInput, origin: RigMacroRunner.Origin, macros: [RigMacro],
        listRows: Int?
    ) {
        switch action {
        case let .midi(address, value):
            runner.sendDirect(address, value: value, momentary: RigBinding.kind(of: input.control) == .momentary)
        case let .native(name):
            guard name != RigBinding.pageParameter || RigBinding.supportsPageParameter(on: input.control) else {
                return
            }
            // MIDI has no panel: a page action applies to both.
            let delta = listRows ?? (input.isRelative ? input.value : 1)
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
        bypassed.removeAll()
        workspace?.resetBridgeControls()
        modifiers = []
    }
}

private extension RigControls {
    func releaseDirect(_ actions: [RigAction]) {
        for case let .midi(address, value) in actions {
            runner.sendDirect(address, value: value)
        }
    }
}
