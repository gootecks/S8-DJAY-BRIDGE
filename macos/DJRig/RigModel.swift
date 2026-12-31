import Combine
import DjaySidebar
import Foundation
import OSLog
import S8Views

@MainActor
final class RigModel: ObservableObject {
    enum Phase: Equatable {
        case recovering, ready, starting, stopping, quitting
    }

    private enum ReceiverConnection: String {
        case disconnected, bundled, external
    }

    let hardware: RigHardware
    let service: RigService
    let sessionDetails = SessionDetailsStore()
    let workspace: RigWorkspace
    let preflight: RigPreflightMonitor
    let shows: RigShows
    let controls: RigControls
    let audience: AudienceManager
    @Published private(set) var panels: RigPanels
    @Published private(set) var replay: PracticeReplay?
    @Published private(set) var retryingService = false
    @Published private(set) var titleRefresh: Task<Void, Never>?
    @Published private(set) var refreshFailure: String?
    @Published private(set) var automaticTitleRefreshEnabled: Bool
    @Published private(set) var phase: Phase = .recovering
    @Published private(set) var layout: RigLayout
    @Published private(set) var exampleError: String?
    private static let layoutKey = "DJRig.layout"
    private static let migratedKey = "DJRig.pinsMigrated"
    private static let automaticTitleRefreshKey = "DJRig.automaticTitleRefresh"
    private static let receiverLogger = Logger(subsystem: "com.gootecks.dj-rig", category: "Receiver")
    private let defaults: UserDefaults
    private let session: RigSession
    private var monitor: Task<Void, Never>?
    private var operation: Task<Void, Never>?
    private var output = RigPageOutput()
    private var workspaceChanges: AnyCancellable?
    private var forwarding: [AnyCancellable] = []
    private var renderScheduled = false
    private var receiverConnection: ReceiverConnection = .disconnected
    private var lastLoggedRefreshWait: RigTitleRecovery.Blocker?
    private var serviceRetry: Task<Void, Never>?
    private var readoutUptime: TimeInterval?
    private var startupTitleRecovery = RigTitleRecovery()
    private var forwardingRecovery = RigForwardingRecovery()

    init(
        defaults: UserDefaults = .standard,
        shows: RigShows? = nil, preflight: RigPreflightMonitor? = nil, controls: RigControls? = nil,
        hardware: RigHardware? = nil, service: RigService? = nil, session: RigSession? = nil,
        audience audienceManager: AudienceManager? = nil
    ) {
        self.defaults = defaults
        self.hardware = hardware ?? RigHardware()
        self.service = service ?? RigService()
        audience = audienceManager ?? AudienceManager()
        let controls = controls ?? RigControls()
        if let session {
            self.session = session
        } else {
            let feed = RigFeed(runLog: .shared)
            self.session = RigSession(feed: feed, savedCues: RigSavedCues())
            controls.requestMixTag = { [weak feed] in feed?.requestMixTag() }
        }
        workspace = RigWorkspace(defaults: defaults)
        panels = RigPanels()
        workspace.audience = audience
        workspace.configureBrowse(ProofBrowse(send: self.hardware.sendLoad))
        workspace.browseReadout = self.session.liveBrowseReadout
        let preflight = preflight ?? RigPreflightMonitor()
        let shows = shows ?? RigShows()
        self.preflight = preflight
        workspace.preflight = preflight
        self.shows = shows
        self.controls = controls
        layout = RigLayout(rawValue: defaults.string(forKey: Self.layoutKey) ?? "") ?? .standard
        automaticTitleRefreshEnabled = defaults.bool(forKey: Self.automaticTitleRefreshKey)
        restoreSelection()
        mirrorSelection()
        shows.isLocked = { [weak preflight] in preflight?.locked ?? false }
        controls.attach(workspace: workspace, shows: shows, preflight: preflight)
        controls.confirmedPlaying = { [weak self] deck in self?.confirmedPlaying(deck) }
        self.hardware.onControl = { [weak controls] line in controls?.handle(line) }
        self.hardware.onControlEnd = { [weak controls] in controls?.bridgeDidStop() }
        observePresentationChanges()
        configureShowPresentation()
    }

    func launch() {
        startupTitleRecovery.begin(at: ProcessInfo.processInfo.systemUptime)
        preflight.start()
        session.start()
        service.start()
        monitor = Task { [weak self] in
            while !Task.isCancelled {
                let routes = self?.needsAudienceMix == true ? await AudienceRoute.read() : nil
                guard !Task.isCancelled else { return }
                self?.poll(routes: routes)
                try? await Task.sleep(nanoseconds: self?.monitorDelayNanoseconds ?? 250_000_000)
            }
        }
        perform(.recovering) { [weak self] hardware in
            guard let self else { return }
            await hardware.recover(allowRestore: !isLocked)
        }
    }

    func chooseLayout(_ layout: RigLayout) {
        guard canChangeLayout, layout != self.layout else { return }
        self.layout = layout
        defaults.set(layout.rawValue, forKey: Self.layoutKey)
    }

    func beginReplay(_ document: PracticeDocument) -> Bool {
        guard canStart, !isLocked, !retryingService, workspace.browseLoad == nil,
              let cursor = PracticeReplay(document), controls.pauseForReplay() else { return false }
        replay = cursor
        return true
    }

    func endReplay() {
        guard replay != nil, phase != .quitting else { return }
        replay = nil
        controls.resume()
    }

    func showExample(from url: URL? = Bundle.main.url(forResource: "Example", withExtension: "json")) {
        guard replay == nil, !isLocked else { return }
        do {
            guard let url else { throw CocoaError(.fileNoSuchFile) }
            panels.example = try DeckSnapshot.load(url)
            exampleError = nil
        } catch {
            exampleError = "Couldn’t open the bundled example: \(error.localizedDescription)"
        }
    }

    /// Leaving the laptop-only example never changes the performance configuration.
    func showLive() {
        panels.example = nil
        exampleError = nil
    }

    func startConfirmed() {
        guard canStart else { return }
        cancelStartupRefresh()
        let selectedLayout = layout.rawValue
        let browseRoute = workspace.browseRoute
        perform(.starting) { [weak self] hardware in
            guard let self else { return }
            await hardware.start(layout: selectedLayout, browseRoute: browseRoute, allowMappingChanges: !isLocked)
        }
    }

    func stop() {
        guard canStop else { return }
        perform(.stopping, when: \.canStop) { await $0.stop() }
    }

    func retryRecovery() {
        guard canRetryRecovery else { return }
        perform(.recovering, when: \.canRetryRecovery) { await $0.recover() }
    }

    /// Restarts the bundled djaykit supervisor after it gave up. Only one retry runs at a time.
    func retryService() {
        guard canRetryService else { return }
        retryingService = true
        serviceRetry = Task { [weak self] in
            guard let self else { return }
            defer {
                retryingService = false
                serviceRetry = nil
            }
            guard !isLocked, phase == .ready, !panels.readout.isServiceConnected else { return }
            await service.stop()
            if phase != .quitting, !Task.isCancelled {
                service.start() // Finish a retry already in progress; don't leave the service stopped.
            }
        }
    }

    /// Normal quit, even while locked: stop controls first so nothing sends, then release everything.
    func shutdown() async {
        phase = .quitting
        monitor?.cancel()
        monitor = nil
        audience.shutdown()
        controls.cancel()
        preflight.stop()
        serviceRetry?.cancel()
        titleRefresh?.cancel()
        await titleRefresh?.value
        session.stop()
        await serviceRetry?.value
        async let stoppedService: Void = service.stop()
        await hardware.stop()
        await operation?.value
        await hardware.recover()
        await stoppedService
    }

    private func perform(
        _ phase: Phase, when allowed: KeyPath<RigModel, Bool>? = nil,
        action: @escaping @MainActor (RigHardware) async -> Void
    ) {
        if allowed == nil {
            self.phase = phase
        }
        operation = Task { [weak self] in
            guard let self else { return }
            if let allowed {
                guard self[keyPath: allowed] else { return }
                self.phase = phase
            } else if self.phase != phase {
                return
            }
            await action(hardware)
            guard self.phase == phase else { return }
            operation = nil
            self.phase = .ready
            poll()
        }
    }

    /// Migrate legacy C/D choices only; an existing workspace pin wins.
    private func restoreSelection() {
        guard !defaults.bool(forKey: Self.migratedKey) else { return }
        for side in [RigSelection.Side.left, .right] {
            let deck = defaults.integer(forKey: side.key)
            defaults.removeObject(forKey: side.key)
            guard workspace.pinnedDeck(side.panel) == nil, side.decks.last == deck else { continue }
            workspace.select(deck, on: side.panel)
        }
        defaults.set(true, forKey: Self.migratedKey)
    }
}

extension RigModel {
    func setAutomaticTitleRefresh(_ enabled: Bool) {
        guard !enabled || !isLocked else { return }
        automaticTitleRefreshEnabled = enabled
        defaults.set(enabled, forKey: Self.automaticTitleRefreshKey)
        if !enabled, startupTitleRecovery.receiverLoss == 0 {
            cancelStartupRefresh()
        }
    }

    private func cancelStartupRefresh() {
        if let blocker = startupTitleRecovery.blocker, refreshFailure == blocker.rawValue {
            refreshFailure = nil
        }
        startupTitleRecovery.consume()
        logRefreshWait()
    }

    func refreshTitlesConfirmed() {
        let logger = RigTitleRecovery.logger
        logger.notice("Title refresh: operator confirmed all four decks stopped")
        guard titleRefresh == nil else {
            logger.notice("Title refresh: another refresh is already in progress")
            return
        }
        if let refusal = manualTitleRefreshRefusal {
            if refreshFailure != refusal {
                logger.notice("Title refresh: operator request refused by safety checks")
            }
            refreshFailure = refusal
            return
        }
        startupTitleRecovery.consume()
        logRefreshWait()
        refreshTitles(automatically: false)
    }

    func deferRefresh(_ blocker: RigTitleRecovery.Blocker, forwarding: Bool) -> Bool {
        let deferred = forwarding ? blocker == .focus && forwardingRecovery.waitForFocus()
            : startupTitleRecovery.deferStartupReceiver(for: blocker)
        logRefreshWait()
        return deferred
    }

    private var refreshWait: RigTitleRecovery.Blocker? {
        forwardingRecovery.waitingForFocus ? .focus : startupTitleRecovery.blocker
    }

    private func logRefreshWait() {
        let wait = refreshWait
        guard wait != lastLoggedRefreshWait else { return }
        lastLoggedRefreshWait = wait
        switch wait {
        case .focus: RigTitleRecovery.logger.notice("Title refresh: waiting for foreground focus")
        case .editor: RigTitleRecovery.logger.notice("Title refresh: waiting for Controller Editor to quit")
        case nil: RigTitleRecovery.logger.notice("Title refresh: guarded wait cleared")
        }
    }

    private func logReceiverConnection(_ readout: RigReadout) {
        let connection: ReceiverConnection = if !readout.isServiceConnected {
            .disconnected
        } else {
            service.isUsingBundled ? .bundled : .external
        }
        guard connection != receiverConnection else { return }
        receiverConnection = connection
        Self.receiverLogger.notice("Receiver connection: \(connection.rawValue, privacy: .public)")
    }

    private func observeStartupTitles(at now: TimeInterval) {
        let eligible = (automaticTitleRefreshEnabled || startupTitleRecovery.receiverLoss > 0)
            && service.isUsingBundled && idleForRefresh && hardware.failure == nil
            && (titleRefresh == nil || startupTitleRecovery.startupAttempt != nil)
        if startupTitleRecovery.observeStartup(
            panels.readout, eligible: eligible, focused: { DjayOSCSettings.hasRefreshFocus },
            editorRunning: { RigLiveProbe().isControllerEditorRunning() }, at: now
        ) {
            refreshTitles(automatically: true)
        }
    }

    private func refreshTitles(automatically: Bool, forwarding: Bool = false) {
        let mode = forwarding ? "forwarding" : automatically ? "automatic" : "manual"
        RigTitleRecovery.logger.notice("Title refresh: starting \(mode, privacy: .public) request")
        refreshFailure = nil
        titleRefresh = Task { [self] in
            defer {
                forwardingRecovery.finish()
                startupTitleRecovery.startupAttempt = nil
                titleRefresh = nil
            }
            refreshFailure = await refreshSender(forwarding: forwarding) {
                try checkTitleRefreshState(
                    forwarding: forwarding, forwardingVerified: forwardingRecovery.permitted,
                    startupVerified: !automatically || startupTitleRecovery.startupAttempt != nil
                )
            }
        }
    }

    private func mirrorSelection() {
        let selection = RigSelection(left: workspace.deck(.left), right: workspace.deck(.right))
        if selection != panels.selection {
            panels.selection = selection
        }
    }

    private func configureShowPresentation() {
        // Only a promoted or restored show changes live state; staging and previews never do.
        shows.onSaveRevision = { [weak self] snapshot, restored in
            guard let self else { return }
            AudienceManager.carryLayoutPreference(
                defaults: defaults, previousLive: shows.liveRevision, snapshot: snapshot, restoring: restored
            )
        }
        shows.onPromote = { [weak self] document in
            guard let self else { return }
            apply(layout: document.layout)
            audience.configureLayout(defaults: defaults, revision: shows.liveRevision)
            AudienceManager.pruneArchivedLayoutPreferences(defaults: defaults, retaining: shows.revisions)
        }
        apply(layout: shows.resolved.layout)
        audience.configureLayout(defaults: defaults, revision: shows.liveRevision)
    }

    private func observePresentationChanges() {
        workspaceChanges = workspace.objectWillChange.sink { [weak self] _ in self?.scheduleRender() }
        // Combine publishes before mutation. Rendering on the next main actor turn reads the final state.
        let audienceChanges = audience.objectWillChange.merge(with: audience.output.objectWillChange)
        forwarding = [
            audience.$armed.removeDuplicates().sink { [weak self] _ in self?.workspace.resetAudienceEncoders() },
            preflight.$locked.removeDuplicates().sink { [weak audience] in audience?.locked = $0 },
            preflight.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() },
            audienceChanges.sink { [weak self] _ in
                guard let self, workspace.page(.left) == .audience || workspace.page(.right) == .audience else {
                    return
                }
                scheduleRender()
            }
        ]
    }

    private func scheduleRender() {
        guard !renderScheduled else { return }
        renderScheduled = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            renderScheduled = false
            if phase != .quitting {
                render()
            }
        }
    }

    var needsAudienceMix: Bool {
        phase == .ready && !showingExample && replay == nil && audience.armed && audience.layers.contains(.nowPlaying)
    }

    func poll(routes: [Int: AudienceRoute]? = nil) {
        mirrorSelection()
        let now = ProcessInfo.processInfo.systemUptime
        let running = phase == .ready && hardware.isRunning
        let previousWait = refreshWait
        if startupTitleRecovery.receiverExited(
            service.receiverLoss, at: now, inhibit: !canChangeLayout || panels.readout.playbackDetected
        ) {
            if forwardingEligible {
                forwardingRecovery.lostReceiver(after: panels.readout, at: now)
            }
            session.replaceReceiver()
        }
        let readout = session.sample(
            running: running, selection: panels.selection, feedbackAvailable: hardware.feedbackAvailable,
            panelsReady: phase == .ready && hardware.panelsReady,
            coachPair: workspace.coachPair
        )
        readoutUptime = now
        workspace.observe(readout)
        workspace.updatePractice(at: now)
        replay?.tick()
        sessionDetails.observe(readout, at: now)
        if readout != panels.readout {
            panels.readout = readout
            service.observe(readout)
        }
        logReceiverConnection(readout)
        preflight.observeService(readout)
        observeStartupTitles(at: now)
        if !forwardingEligible {
            forwardingRecovery = RigForwardingRecovery()
        } else if forwardingRecovery.observe(
            readout, bundled: service.isUsingBundled, at: now, focused: { DjayOSCSettings.hasRefreshFocus }
        ), titleRefresh == nil {
            refreshTitles(automatically: true, forwarding: true)
        }
        if previousWait != refreshWait, refreshFailure == previousWait?.rawValue {
            refreshFailure = refreshWait?.rawValue
        }
        logRefreshWait()
        updateAudienceMix(readout, routes: routes, at: now)
        render()
    }

    private func updateAudienceMix(_ readout: RigReadout, routes: [Int: AudienceRoute]?, at now: TimeInterval) {
        if !needsAudienceMix {
            audience.update(nil)
        } else if let routes {
            // A synchronous poll has no route sample. The live monitor owns route updates.
            audience.update(AudienceFeed.selection(readout: readout, sampledAt: now, now: now, routes: routes))
        }
    }

    /// Confirmed playback for a deck, or nil when the reading is stale, inferred or unknown.
    private func confirmedPlaying(_ deck: Int) -> Bool? {
        guard phase == .ready, !showingExample else { return nil }
        return PerformanceEvidence.playing(
            deck: deck, readout: panels.readout, sampledAt: readoutUptime,
            now: ProcessInfo.processInfo.systemUptime
        )
    }

    func render() {
        mirrorSelection()
        guard replay == nil else { return }
        guard session.allowsPanels else {
            output.reset()
            workspace.clearLoadSubmissions()
            return
        }
        output.render(workspace, decks: panels.readout.decks, present: hardware.present)
    }
}
