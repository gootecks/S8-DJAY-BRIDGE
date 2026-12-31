import Combine
import Foundation

/// Private operator model for the audience surface. Owns the arm state, the
/// wall-clock schedule and the manual override. Only the layout is persisted.
@MainActor
final class AudienceManager: ObservableObject {
    static let latencyLimit = AudienceSchedule.maximumLatencyMilliseconds
    private static let rehearsalStatus = "Rehearsing for 35 minutes. The real midnight cue is suspended. "
        + "All layers will turn off when rehearsal ends."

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
    @Published private(set) var openFailed = false
    @Published private(set) var schedule: AudienceSchedule
    @Published private(set) var scheduleError: String?
    @Published private(set) var remainingSeconds: Int?
    @Published private(set) var systemAudioDevice: AudienceAudioDevice?
    @Published private(set) var systemAudioChanged = false
    @Published private(set) var savedDjayAudio: AudienceDjayAudio?
    /// Private operator opt-in to show the confirmed fresh title and artist.
    /// Always off at start and revoked on disarm, loss and shutdown.
    @Published private(set) var shareTrack = false
    @Published private(set) var layout: AudienceLayout = .fixed
    @Published private(set) var showsArtwork = true
    @Published private(set) var showsTitle = true
    @Published private(set) var showsArtist = true
    @Published private(set) var layers: AudienceLayers = []
    private var layoutStorage: (defaults: UserDefaults, key: String)?
    private var dominantDeck: Int?

    /// nil means the windowed preview on this Mac, never a real audience feed.
    @Published var display: UInt32? {
        didSet {
            if oldValue != display {
                relay.stop()
                if openFailed {
                    openFailed = false
                    status = "Audience output is off."
                }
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
    private let uptime: () -> TimeInterval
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
        displayNotifications: NotificationCenter = .default,
        uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.playback = playback ?? AudiencePlayback()
        self.now = now
        self.uptime = uptime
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

    func safe() {
        relay.stop()
        if rehearsalTarget != nil {
            finishRehearsal()
        } else {
            layers = []
            if armed, !cutActive {
                status = "Safe output: black."
            }
        }
        if armed {
            publish(force: true)
        }
    }

    /// Always allowed, including under Performance Lock.
    func disarm() {
        relay.stop()
        let message = armed || openFailed ? "Disarmed. Output is closed." : status
        if armed {
            presenter.close()
        }
        reset(message: message)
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

    /// Immediate blackout that wins over all layers until resumed.
    func cutToBlack() {
        relay.stop()
        cutActive = true
        guard armed else { return }
        status = "Cut to black. Resume output to restore eligible layers."
        publish(force: true)
    }

    func resume() {
        guard cutActive else { return }
        cutActive = false
        if armed {
            status = rehearsalTarget == nil ? "Output resumed." : Self.rehearsalStatus
            publish(force: true)
        }
    }

    func setLayer(_ layer: AudienceLayers, enabled: Bool) {
        guard armed, layer == .visual || layer == .countdown || layer == .nowPlaying,
              layers.contains(layer) != enabled else { return }
        layers = enabled ? layers.union(layer) : layers.subtracting(layer)
        if !cutActive, rehearsalTarget == nil, status != "Audience layers updated." {
            status = "Audience layers updated."
        }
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
        guard share != shareTrack, !share || !locked else { return }
        shareTrack = share
        publish(force: false)
    }

    func configureLayout(defaults: UserDefaults, revision: String?) {
        let key = Self.liveLayoutKey(revision: revision)
        layoutStorage = (defaults, key)
        let stored = defaults.string(forKey: key).flatMap(AudienceLayout.init(rawValue:)) ?? .fixed
        if layout != stored {
            layout = stored
            publish(force: false)
        }
    }

    func selectLayout(_ value: AudienceLayout) {
        guard !locked, layout != value else { return }
        layout = value
        if let layoutStorage {
            layoutStorage.defaults.set(value.rawValue, forKey: layoutStorage.key)
        }
        publish(force: false)
    }

    func setArtwork(_ enabled: Bool) {
        editVisibility(\.showsArtwork, enabled)
    }

    func setTitle(_ enabled: Bool) {
        editVisibility(\.showsTitle, enabled)
    }

    func setArtist(_ enabled: Bool) {
        editVisibility(\.showsArtist, enabled)
    }

    private func editVisibility(_ property: ReferenceWritableKeyPath<AudienceManager, Bool>, _ enabled: Bool) {
        guard !locked, self[keyPath: property] != enabled else { return }
        self[keyPath: property] = enabled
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
            openFailed = true
            status = "Output did not open: \(failure)"
            recordArmGate(reason: .openFailed)
            return
        }
        openFailed = false
        if destination == nil {
            display = nil
        } else {
            layers = []
            revokeTrack()
        }
        armed = true
        cutActive = false
        status = isPreview
            ? "Use Close / Stop before setting up an audience display."
            : "Verify black on the display, then enable a layer."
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
        status = Self.rehearsalStatus
        if !layers.contains(.countdown) {
            layers.insert(.countdown)
        }
        publish(force: false, at: current)
    }

    private func finishRehearsal() {
        rehearsalTarget = nil
        layers = []
        status = cutActive
            ? "Rehearsal ended. All layers are off; Blackout is still active."
            : "Rehearsal ended. All layers are off."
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
        openFailed = false
        rehearsalTarget = nil
        armed = false
        layers = []
        cutActive = false
        revokeTrack()
        scene = .blackout
        status = message
        remainingSeconds = computeRemaining(to: schedule.target, at: now())
    }

    private func revokeTrack() {
        shareTrack = false
        dominantDeck = nil
        playback.update(nil)
    }

    private func publish(force: Bool, at current: Date? = nil) {
        let current = current ?? now()
        let latency = schedule.latency
        let rehearsalCue = rehearsalTarget?.addingTimeInterval(-latency)
        if let rehearsalCue, current.timeIntervalSince(rehearsalCue) >= AudienceClock.celebrationSeconds {
            finishRehearsal()
        }
        let target = rehearsalTarget ?? schedule.target
        let remaining = computeRemaining(to: target, at: current)
        if remainingSeconds != remaining {
            remainingSeconds = remaining
        }
        guard armed else { return }
        let countdownEnabled = !cutActive && layers.contains(.countdown)
        let clockScene = if rehearsalTarget != nil {
            rehearsalClock.countdownScene(at: current, target: target, latency: latency, visible: countdownEnabled)
        } else {
            clock.countdownScene(at: current, target: target, latency: latency, visible: countdownEnabled)
        }
        let track = !cutActive && clockScene != .celebration && layers.contains(.nowPlaying)
            ? playback.current(sharing: shareTrack, at: uptime()) : nil
        let next = audiencePresentation(clockScene: clockScene, track: track, dominantDeck: &dominantDeck)
        if relay.request != nil, Self.visibility(of: next).isEmpty {
            relay.stop()
        }
        guard force || next != scene else { return }
        if Self.needsLegacyBlackout(from: scene, to: next) {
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
