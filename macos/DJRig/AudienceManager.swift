import Combine
import Foundation

/// Replaceable surface so tests never open a window. `open` returns success.
struct AudiencePresenter {
    var open: (UInt32?) -> Bool
    var present: (PublicScene) -> Void
    var close: () -> Void
    var failure: () -> String
    var closeForQuit: (() -> Void)?
    var closeForLoss: (() -> Void)?
}

/// Private operator model for the audience surface. Owns the arm state, the
/// scene schedule and the manual override. Time comes only from the wall clock,
/// never from djay, the session monitor or the network. Nothing is persisted.
@MainActor
final class AudienceManager: ObservableObject {
    static let latencyLimit = AudienceSchedule.maximumLatencyMilliseconds

    let output: AudienceOutput
    let relay: AudienceRelayController
    @Published var locked = false {
        didSet {
            if locked {
                relay.stop()
            }
            recordArmGate()
        }
    }

    @Published private(set) var armed = false
    @Published private(set) var cutActive = false
    @Published private(set) var scene: PublicScene = .blackout
    @Published private(set) var status = "Audience output is off."
    @Published private(set) var schedule: AudienceSchedule
    @Published private(set) var scheduleError: String?
    @Published private(set) var remainingSeconds: Int?
    @Published private(set) var systemAudioDevice: AudienceAudioDevice?
    @Published private(set) var systemAudioChanged = false
    @Published private(set) var savedDjayAudio: AudienceDjayAudio?
    /// Private operator opt-in to show the confirmed fresh title and artist.
    /// Always off at start and revoked on disarm, loss and shutdown.
    @Published private(set) var shareTrack = false
    @Published var mode: AudienceMode = .blackout {
        didSet {
            if mode == .blackout {
                relay.stop()
            }
        }
    }

    /// nil means the windowed preview on this Mac, never a real audience feed.
    @Published var display: UInt32? {
        didSet {
            if oldValue != display {
                relay.stop()
                recordArmGate()
            }
        }
    }

    @Published var timeZoneText: String
    @Published var latencyText: String

    /// One clock for the whole session. Never reset: its latch is what keeps the
    /// celebration to a single showing across disarm, loss and schedule edits.
    private var clock = AudienceClock()
    private var rehearsalClock = AudienceClock()
    @Published private(set) var rehearsalTarget: Date?
    private let playback: AudiencePlayback
    private var timer: Timer?
    private let now: () -> Date
    private let presenter: AudiencePresenter
    private let systemAudio = AudienceSystemAudio()
    private var savedAudioRefresh: Task<Void, Never>?
    private var displayObserver: AnyCancellable?
    private var lastLoggedArmGate: AudienceArmGate?

    init(
        now: @escaping () -> Date = Date.init,
        presenter custom: AudiencePresenter? = nil,
        output audience: AudienceOutput? = nil,
        relay customRelay: AudienceRelayController? = nil,
        playback: AudiencePlayback? = nil,
        displayNotifications: NotificationCenter = .default
    ) {
        self.playback = playback ?? AudiencePlayback()
        self.now = now
        relay = customRelay ?? AudienceRelayController()
        let audience = audience ?? AudienceOutput()
        output = audience
        presenter = custom ?? AudiencePresenter(
            open: { display in
                audience.open(display: display)
                return audience.active
            },
            present: { scene in audience.present(scene) },
            close: { audience.close() },
            failure: { audience.status },
            closeForQuit: { audience.close(reason: .quit) },
            closeForLoss: { audience.close(reason: .topology) }
        )
        let zone = TimeZone.current.identifier
        schedule = AudienceSchedule(timeZoneID: zone, latencyMilliseconds: 0)
        timeZoneText = zone
        latencyText = "0"
        audience.onLoss = { [weak self] in
            guard let self else { return }
            let recovery = isPreview ? "Open Preview on Mac to try again."
                : "Reconnect in Displays, then select and arm again."
            outputLost(message: "\(output.status) \(recovery)")
        }
        remainingSeconds = computeRemaining(to: schedule.target, at: now())
        displayObserver = AudienceArmGate.observeDisplays(in: displayNotifications) { [weak self] in
            self?.refreshDisplays()
        }
        recordArmGate()
    }

    deinit { timer?.invalidate() }

    /// True when the armed output is the windowed preview, not a real display.
    var isPreview: Bool {
        armed && display == nil
    }

    var canArm: Bool {
        !armed && !locked
    }

    /// Time zone and latency are frozen while Performance Lock is on.
    var scheduleEditable: Bool {
        !locked && rehearsalTarget == nil
    }

    var outputLabel: String {
        guard armed else { return "OFF" }
        if display == nil {
            return "PREVIEW WINDOW on this Mac. Not the audience output."
        }
        let name = output.destinations.first { $0.id == display }?.name ?? "secondary display"
        return "LIVE on \(name)"
    }

    var targetDescription: String {
        guard let target = rehearsalTarget ?? schedule.target else { return "No valid target. Fix time zone." }
        var style = Date.FormatStyle(date: .abbreviated, time: .standard)
        style.timeZone = TimeZone(identifier: schedule.timeZoneID) ?? .current
        return target.formatted(style)
    }

    func safe() {
        relay.stop()
        rehearsalTarget = nil
        mode = .blackout
        cutActive = false
        if armed {
            status = "Safe output: black."
            publish(force: true)
        }
    }

    /// Always allowed, including under Performance Lock.
    func disarm() {
        relay.stop()
        if armed {
            presenter.close()
            reset(message: "Disarmed. Output is closed.")
        }
        refreshDisplays()
    }

    func shutdown() {
        relay.stop()
        systemAudio.stop()
        savedAudioRefresh?.cancel()
        (presenter.closeForQuit ?? presenter.close)()
        reset(message: "Audience output is off.")
        recordArmGate()
    }

    // MARK: Manual override

    /// Immediate blackout that wins over every mode until resumed.
    func cutToBlack() {
        relay.stop()
        cutActive = true
        guard armed else { return }
        status = "Cut to black. Resume to return to the scene."
        publish(force: true)
    }

    func resume() {
        guard cutActive else { return }
        cutActive = false
        if armed {
            status = "Scene resumed."
            publish(force: true)
        }
    }

    func selectMode(_ newMode: AudienceMode) {
        if rehearsalTarget != nil, newMode != .countdown {
            rehearsalTarget = nil
            status = "Rehearsal ended. Manual scene selected."
        }
        mode = newMode
        publish(force: false)
    }

    // MARK: Inputs

    func refreshAudioRoutes() {
        systemAudio.refresh { [weak self] in self?.recordSystemAudio($0) }
        savedAudioRefresh?.cancel()
        savedAudioRefresh = Task { [weak self] in
            let worker = Task.detached(priority: .utility) { AudienceDjayAudio.read() }
            let saved = await worker.value
            guard !Task.isCancelled else { return }
            self?.recordSavedAudio(saved)
        }
    }

    func recordSavedAudio(_ saved: AudienceDjayAudio) {
        savedDjayAudio = saved
        if let request = relay.request, request.sourceUID != saved.relaySourceUID {
            relay.stop(fault: "djay’s saved S8 Main/Cue route changed or is unavailable.")
        }
    }

    func recordSystemAudio(_ device: AudienceAudioDevice?) {
        if let request = relay.request, request.macOutput != device {
            relay.stop(fault: "The Mac’s audio output changed. Check it before restarting.")
        }
        if let previousUID = systemAudioDevice?.uid, previousUID != device?.uid, !systemAudioChanged {
            systemAudioChanged = true
        }
        if systemAudioDevice != device {
            systemAudioDevice = device
        }
    }

    func update(_ selection: AudienceFeed.Selection?) {
        guard playback.update(selection) else { return }
        publish(force: false)
    }

    func setShareTrack(_ share: Bool) {
        guard share != shareTrack else { return }
        shareTrack = share
        publish(force: false)
    }

    /// Validates the entry fields; the previous schedule stays if either is bad.
    func applySchedule() {
        guard rehearsalTarget == nil else { return }
        guard !locked else {
            scheduleError = "Performance Lock is on. Unlock to change the schedule."
            return
        }
        let zone = timeZoneText.trimmingCharacters(in: .whitespaces)
        guard TimeZone(identifier: zone) != nil else {
            scheduleError = "Unknown time zone. Use a name like America/New_York."
            return
        }
        let trimmed = latencyText.trimmingCharacters(in: .whitespaces)
        guard let delay = Int(trimmed), (0 ... Self.latencyLimit).contains(delay) else {
            scheduleError = "Latency must be whole milliseconds from 0 to \(Self.latencyLimit)."
            return
        }
        scheduleError = nil
        timeZoneText = zone
        latencyText = String(delay)
        schedule = AudienceSchedule(timeZoneID: zone, latencyMilliseconds: delay)
        publish(force: false)
    }
}

extension AudienceManager {
    var armBlocker: String? {
        armDenial?.message
    }

    private var selectionIsStale: Bool {
        guard let display else { return false }
        return !output.destinations.contains { $0.id == display }
    }

    private var armDenial: AudienceArmGate.Reason? {
        if armed {
            return .alreadyArmed
        }
        if locked {
            return .locked
        }
        if display != nil, !selectionIsStale {
            return nil
        }
        if !output.destinations.isEmpty {
            return display == nil ? .chooseDisplay : .staleSelection
        }
        return AudienceArmGate.Reason(rejection: output.setupIssue)
    }

    func refreshDisplays() {
        output.refreshDestinations()
        checkRelayDisplay()
        if selectionIsStale {
            if armed {
                (presenter.closeForLoss ?? presenter.close)()
                clearAfterLoss(message: "Display lost. Output closed. Choose a display and arm again.")
            } else {
                recordArmGate(reason: .staleSelection)
                display = nil
                status = AudienceArmGate.Reason.staleSelection.message ?? status
            }
        }
        recordArmGate()
    }

    /// Explicit arm of the chosen destination. Refresh independently of the Mac pane.
    func arm() {
        if display == nil {
            armPreview()
        } else {
            armDisplay()
        }
    }

    /// Always opens an external feed in black, never in the last selected scene.
    func armDisplay() {
        guard permitsArmRequest() else { return }
        let selection = display
        refreshDisplays()
        guard selection == display else { return } // Refresh discarded the stale selection.
        if let armBlocker {
            status = armBlocker
            return
        }
        if let display {
            openDestination(display)
        }
    }

    /// Opens a local preview without touching the selection unless opening succeeds.
    func armPreview() {
        guard permitsArmRequest() else { return }
        openDestination(nil)
    }

    private func permitsArmRequest() -> Bool {
        guard !armed else { return false }
        guard !locked else {
            status = armBlocker ?? status
            return false
        }
        return true
    }

    private func openDestination(_ destination: UInt32?) {
        guard presenter.open(destination) else {
            let failure = presenter.failure()
            refreshDisplays()
            status = "Output did not open: \(failure)"
            recordArmGate(reason: .openFailed)
            return
        }
        if destination == nil {
            display = nil
        } else {
            mode = .blackout
            shareTrack = false
        }
        armed = true
        cutActive = false
        status = isPreview
            ? "Use Close / Stop before setting up an audience display."
            : "Verify black on the display, then select a scene."
        recordArmGate()
        startTimer()
        publish(force: true)
    }

    private func recordArmGate(reason: AudienceArmGate.Reason? = nil) {
        let gate = AudienceArmGate(
            locked: locked, armed: armed, selected: display, eligible: output.destinations.map(\.id),
            reason: reason ?? armDenial ?? .ready
        )
        guard gate != lastLoggedArmGate else { return }
        lastLoggedArmGate = gate
        RigRunLog.shared.record(gate.event)
    }

    func toggleRehearsal() {
        if rehearsalTarget != nil {
            safe()
            return
        }
        guard armed, !locked, !cutActive, scheduleError == nil else { return }
        let current = now()
        clock.suspend()
        rehearsalClock = AudienceClock()
        rehearsalTarget = current.addingTimeInterval(35 * 60)
        status = "Rehearsing for 35 minutes. The real midnight cue is suspended."
        mode = .countdown
        publish(force: false, at: current)
    }

    func tick() {
        publish(force: false)
    }

    /// Display lost: already blanked by the output. No automatic reconnect.
    func outputLost(message: String = "Display lost. Output closed. Choose a display and arm again.") {
        output.refreshDestinations()
        clearAfterLoss(message: message)
    }

    private func clearAfterLoss(message: String) {
        reset(message: message)
        recordArmGate(reason: .displayLost)
        display = nil
        recordArmGate()
    }

    private func reset(message: String) {
        relay.stop()
        stopTimer()
        clock.suspend()
        if rehearsalTarget != nil {
            rehearsalTarget = nil
            mode = .blackout
        }
        armed = false
        cutActive = false
        shareTrack = false
        playback.update(nil)
        scene = .blackout
        status = message
        remainingSeconds = computeRemaining(to: schedule.target, at: now())
    }

    private func computeRemaining(to target: Date?, at current: Date) -> Int? {
        guard let target else { return nil }
        let cue = target.addingTimeInterval(-schedule.latency)
        return max(0, Int(cue.timeIntervalSince(current).rounded(.up)))
    }

    private func publish(force: Bool, at current: Date? = nil) {
        let current = current ?? now()
        let latency = schedule.latency
        let rehearsalCue = rehearsalTarget?.addingTimeInterval(-latency)
        if let rehearsalCue, current.timeIntervalSince(rehearsalCue) >= AudienceClock.celebrationSeconds {
            rehearsalTarget = nil
            mode = .blackout
            cutActive = false
            status = "Rehearsal ended. Output is black."
        }
        let target = rehearsalTarget ?? schedule.target
        let remaining = computeRemaining(to: target, at: current)
        if remainingSeconds != remaining {
            remainingSeconds = remaining
        }
        guard armed else { return }
        let effectiveMode = cutActive ? .blackout : mode
        let next: PublicScene = if rehearsalTarget != nil {
            rehearsalClock.scene(at: current, target: target, latency: latency, mode: effectiveMode, track: nil)
        } else {
            clock.scene(
                at: current, target: target, latency: latency, mode: effectiveMode,
                track: playback.current(sharing: shareTrack)
            )
        }
        guard force || next != scene else { return }
        if AudienceArtModel.needsBlackout(from: scene, to: next) {
            presenter.present(.blackout)
        }
        scene = next
        presenter.present(next)
    }

    private func startTimer() {
        stopTimer()
        let ticker = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        ticker.tolerance = 0.02
        RunLoop.main.add(ticker, forMode: .common)
        timer = ticker
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }
}
