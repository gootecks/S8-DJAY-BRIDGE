import Combine
import DjaySidebar
import Foundation
import S8Views

@MainActor
final class RigModel: ObservableObject {
    enum Phase: Equatable {
        case recovering, ready, starting, stopping, quitting
    }

    let hardware: RigHardware
    let service: RigService
    let sessionDetails = SessionDetailsStore()
    let workspace: RigWorkspace
    let preflight: RigPreflightMonitor
    let shows: RigShows
    let controls: RigControls
    let audience = AudienceManager()
    @Published private(set) var panels: RigPanels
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
    private let defaults: UserDefaults
    private let session: RigSession
    private var monitor: Task<Void, Never>?
    private var operation: Task<Void, Never>?
    private var output = RigPageOutput()
    private var workspaceChanges: AnyCancellable?
    private var forwarding: [AnyCancellable] = []
    private var pollScheduled = false
    private var serviceRetry: Task<Void, Never>?
    private var readoutUptime: TimeInterval?
    private var startupTitleRecovery = RigTitleRecovery()
    private var automaticTitleEvidence: RigTitleRecovery.Evidence?

    init(
        defaults: UserDefaults = .standard,
        shows: RigShows? = nil, preflight: RigPreflightMonitor? = nil, controls: RigControls? = nil,
        hardware: RigHardware? = nil, service: RigService? = nil, session: RigSession? = nil
    ) {
        self.defaults = defaults
        self.hardware = hardware ?? RigHardware()
        self.service = service ?? RigService()
        let controls = controls ?? RigControls()
        if let session {
            self.session = session
        } else {
            let feed = RigFeed()
            self.session = RigSession(feed: feed, savedCues: RigSavedCues())
            controls.requestMixTag = { [weak feed] in feed?.requestMixTag() }
        }
        workspace = RigWorkspace(defaults: defaults)
        panels = RigPanels()
        workspace.configureBrowse(ProofBrowse(send: self.hardware.sendLoad))
        workspace.browseReadout = self.session.liveBrowseReadout
        let preflight = preflight ?? RigPreflightMonitor()
        let shows = shows ?? RigShows()
        self.preflight = preflight
        self.shows = shows
        self.controls = controls
        layout = RigLayout(rawValue: defaults.string(forKey: Self.layoutKey) ?? "") ?? .standard
        automaticTitleRefreshEnabled = defaults.bool(forKey: Self.automaticTitleRefreshKey)
        restoreSelection()
        mirrorSelection()
        shows.isLocked = { [weak preflight] in preflight?.locked ?? false }
        preflight.$locked.removeDuplicates().assign(to: &audience.$locked)
        controls.attach(workspace: workspace, shows: shows, preflight: preflight)
        controls.confirmedPlaying = { [weak self] deck in self?.confirmedPlaying(deck) }
        self.hardware.onControl = { [weak controls] line in controls?.handle(line) }
        self.hardware.onControlEnd = { [weak controls] in controls?.bridgeDidStop() }
        workspaceChanges = workspace.objectWillChange.sink { [weak self] _ in self?.schedulePoll() }
        // Re-render this model, and so the views that observe it, whenever the lock changes.
        forwarding = [preflight.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }]
        // Only a promoted or restored show changes live state; staging and previews never do.
        shows.onPromote = { [weak self] document in self?.apply(layout: document.layout) }
        apply(layout: shows.resolved.layout)
    }

    func launch() {
        startupTitleRecovery.begin(at: ProcessInfo.processInfo.systemUptime)
        preflight.start()
        session.start()
        service.start()
        monitor = Task { [weak self] in
            while !Task.isCancelled {
                self?.poll()
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
        }
        perform(.recovering) { [weak self] hardware in
            guard let self else { return }
            await hardware.recover(allowRestore: !isLocked)
        }
    }

    func select(_ deck: Int, on side: RigSelection.Side) {
        guard !showingExample, side.decks.contains(deck) else { return }
        workspace.select(deck, on: side.panel)
        render()
    }

    func chooseLayout(_ layout: RigLayout) {
        guard canChangeLayout, layout != self.layout else { return }
        self.layout = layout
        defaults.set(layout.rawValue, forKey: Self.layoutKey)
    }

    func setBrowseRoute(_ route: RigBrowseRoute) {
        guard canChangeLayout else { return }
        workspace.browseRoute = route
    }

    func setLayoutDocument(_ document: RigLayoutDocument) {
        guard !isLocked else { return }
        workspace.layoutDocument = document
    }

    func showExample(from url: URL? = Bundle.main.url(forResource: "Example", withExtension: "json")) {
        guard !isLocked else { return }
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
        startupTitleRecovery.consume()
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
    var canRefreshTitles: Bool {
        titleRefresh == nil && refreshAllowed
    }

    private var refreshAllowed: Bool {
        canChangeLayout && !hardware.needsRecovery && !retryingService && !showingExample
            && panels.readout.needsSenderRefresh && !panels.readout.playbackDetected
    }

    func setAutomaticTitleRefresh(_ enabled: Bool) {
        guard !enabled || !isLocked else { return }
        automaticTitleRefreshEnabled = enabled
        defaults.set(enabled, forKey: Self.automaticTitleRefreshKey)
        if !enabled {
            automaticTitleEvidence = nil
            _ = startupTitleRecovery.observe(nil, at: ProcessInfo.processInfo.systemUptime)
        }
    }

    func refreshTitlesConfirmed() {
        guard canRefreshTitles else { return }
        startupTitleRecovery.consume()
        refreshTitles(automatically: false)
    }

    private func observeStartupTitles(at now: TimeInterval) {
        if panels.readout.playbackDetected {
            startupTitleRecovery.consume()
        }
        guard automaticTitleEvidence != nil || startupTitleRecovery.isWatching(at: now) else { return }
        let eligible = (automaticTitleRefreshEnabled || startupTitleRecovery.receiverLoss > 0)
            && service.isUsingBundled && refreshAllowed
            && hardware.failure == nil && startupTitleRecovery.isInStartup(at: now)
        let evidence = eligible ? panels.readout.stoppedStartupEvidence : nil

        if let automaticTitleEvidence {
            // A change is terminal for this attempt, even if the same state returns while AX is waiting.
            if automaticTitleEvidence != evidence || !startupTitleRecovery.continueAttempt(at: now) {
                self.automaticTitleEvidence = nil
            }
        } else if titleRefresh == nil, let stable = startupTitleRecovery.observe(evidence, at: now) {
            automaticTitleEvidence = stable
            refreshTitles(automatically: true)
        }
    }

    private func refreshTitles(automatically: Bool) {
        refreshFailure = nil
        titleRefresh = Task { [self] in
            defer {
                automaticTitleEvidence = nil
                titleRefresh = nil
            }
            do {
                guard let receiver = await service.verifiedReceiver() else {
                    refreshFailure = "DJ Rig could not verify that its receiver owns both ports. OSC was not changed."
                    return
                }
                try await DjayOSCSettings.refresh {
                    guard !Task.isCancelled, phase == .ready else { return false }
                    let probe = RigLiveProbe()
                    guard probe.competingOwners().isEmpty, probe.blockingApplications().isEmpty,
                          !probe.isControllerEditorRunning() else { return false }
                    poll()
                    return service.stillUsesReceiver(receiver) && refreshAllowed
                        && (!automatically || automaticTitleEvidence != nil)
                }
            } catch let failure as DjayOSCSettings.Failure {
                refreshFailure = failure.rawValue
            } catch {
                refreshFailure = error.localizedDescription
            }
        }
    }

    private func mirrorSelection() {
        let selection = RigSelection(left: workspace.deck(.left), right: workspace.deck(.right))
        if selection != panels.selection {
            panels.selection = selection
        }
    }

    private func schedulePoll() {
        guard !pollScheduled else { return }
        pollScheduled = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            pollScheduled = false
            if phase != .quitting {
                render()
            }
        }
    }

    func poll() {
        mirrorSelection()
        let now = ProcessInfo.processInfo.systemUptime
        let running = phase == .ready && hardware.isRunning
        if startupTitleRecovery.receiverExited(
            service.receiverLoss, at: now, inhibit: !canChangeLayout || panels.readout.playbackDetected
        ) {
            automaticTitleEvidence = nil
            session.replaceReceiver()
        }
        let readout = session.sample(
            running: running, selection: panels.selection, feedbackAvailable: hardware.feedbackAvailable,
            coachPair: workspace.coachPair
        )
        readoutUptime = now
        workspace.observe(readout)
        sessionDetails.observe(readout, at: now)
        if readout != panels.readout {
            panels.readout = readout
            service.observe(readout)
        }
        preflight.observeService(readout)
        observeStartupTitles(at: now)
        publishAudience(now: now)
        render()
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
        guard session.allowsPanels else {
            output.reset()
            workspace.clearLoadSubmissions()
            return
        }
        let decks = panels.readout.decks
        guard let pair = output.next(
            left: workspace.input(.left, decks: decks), right: workspace.input(.right, decks: decks)
        ) else { return }
        hardware.present(left: pair.left, right: pair.right)
        workspace.submitLoadContext(pair.left, on: .left)
        workspace.submitLoadContext(pair.right, on: .right)
    }

    private func publishAudience(now: TimeInterval) {
        guard phase == .ready, !showingExample else {
            audience.update(track: nil)
            return
        }
        audience.update(track: AudienceFeed.track(readout: panels.readout, sampledAt: readoutUptime, now: now))
    }
}

private extension RigModel {
    /// A promoted show's layout replaces the workspace layout once; later edits are not overwritten.
    func apply(layout: RigLayoutDocument?) {
        guard let layout, workspace.layoutDocument != layout else { return }
        workspace.layoutDocument = layout
    }
}
