import Combine
import Foundation

/// Probes the MIDI inputs the user picked by waiting for real events, tracks djaykit freshness and
/// holds the Performance Lock. It reads selected sources only; it never touches the S8, Native
/// Instruments software or the primary mapping, and its only output is DJ Rig's own virtual port.
@MainActor
final class RigPreflightMonitor: ObservableObject {
    private struct Link {
        var sourceID: Int32
        var serial: Int
        var connectedAt: Date
        var lastInput: Date?
        var returned: Bool
    }

    @Published private(set) var locked = false
    @Published private(set) var items: [RigPreflightItem] = []
    @Published private(set) var level = RigPreflightLevel.checking
    @Published private(set) var sources: [RigMIDISource] = []
    @Published private(set) var selections: [RigEndpointRole: RigEndpointSelection] = [:]
    @Published private(set) var notice: String?
    /// Called for every note or controller message from a selected input: role, address, value (0 is release).
    var onRoleInput: ((RigEndpointRole, String, Int) -> Void)?
    /// Called when a role's live connection ends: unplugged, reselected, cleared, or the monitor stopped
    /// or restarted. Not called when a connection attempt fails, because nothing was ever attached.
    var onDeparture: ((RigEndpointRole) -> Void)?

    private let backend: RigMIDIBackend
    private let store: RigPreflightStore?
    private let now: () -> Date
    private let probeWindow: TimeInterval
    private let serviceFreshness: TimeInterval
    private var settings: RigPreflightSettings
    private var links: [RigEndpointRole: Link] = [:]
    private var departed: Set<RigEndpointRole> = []
    private var serial = 0
    private var running = false
    private var dirty = false
    private var service = RigServiceState.unknown
    private var serviceObservedAt: Date?
    private var timer: Task<Void, Never>?

    convenience init() {
        self.init(backend: RigCoreMIDI(), store: .standard)
    }

    init(
        backend: RigMIDIBackend, store: RigPreflightStore?, now: @escaping () -> Date = Date.init,
        probeWindow: TimeInterval = 10, serviceFreshness: TimeInterval = 8
    ) {
        self.backend = backend
        self.store = store
        self.now = now
        self.probeWindow = probeWindow
        self.serviceFreshness = serviceFreshness
        settings = store?.load() ?? RigPreflightSettings()
        selections = Self.decode(settings.selections)
        recompute()
    }

    // MARK: Lifecycle

    func start() {
        guard !running else { return }
        do {
            try backend.start()
        } catch {
            notice = error.localizedDescription
            recompute()
            return
        }
        notice = nil
        running = true
        backend.onSetupChange = { [weak self] in self?.refresh() }
        refresh()
        timer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                self?.tick()
            }
        }
    }

    /// Always allowed: stopping the monitor closes only DJ Rig's own MIDI ports.
    func stop() {
        timer?.cancel()
        timer = nil
        backend.onSetupChange = nil
        backend.stop()
        running = false
        let gone = RigEndpointRole.allCases.filter { links[$0] != nil }
        links = [:]
        departed = []
        sources = []
        flush()
        recompute()
        for role in gone {
            onDeparture?(role)
        }
    }

    // MARK: Lock

    func lock() {
        locked = true
    }

    /// The view asks for confirmation before calling this.
    func unlock() {
        locked = false
        flush()
    }

    // MARK: Selection (blocked while locked)

    /// Chooses the input for a role; nil clears it. Returns false when refused.
    @discardableResult
    func select(_ role: RigEndpointRole, source: RigMIDISource?) -> Bool {
        guard !locked else {
            notice = "Unlock to change inputs."
            return false
        }
        if let source {
            if let reason = source.protectionReason {
                notice = "\(source.name): \(reason)"
                return false
            }
            if let other = selections.first(where: { $0.key != role && $0.value.id == source.id }) {
                notice = "\(source.name) is already used for \(other.key.title)."
                return false
            }
            selections[role] = RigEndpointSelection(id: source.id, name: source.name)
        } else {
            selections[role] = nil
        }
        notice = nil
        settings.selections = Self.encode(selections)
        persist()
        if running {
            refresh()
        } else {
            recompute()
        }
        return true
    }

    /// Re-selects the endpoints that last proved they worked.
    @discardableResult
    func restoreLastWorking() -> Bool {
        guard !locked else {
            notice = "Unlock to change inputs."
            return false
        }
        selections = Self.decode(settings.lastWorking)
        settings.selections = settings.lastWorking
        persist()
        if running {
            refresh()
        } else {
            recompute()
        }
        return true
    }

    /// Restarts the MIDI client to recover from a bad state. Refused while locked.
    func restart() {
        guard !locked else {
            notice = "Unlock to restart MIDI."
            return
        }
        stop()
        start()
    }

    // MARK: Service and output

    /// A connected provider or replayed baseline does not prove current telemetry.
    func observeService(_ readout: RigReadout) {
        switch readout.source?.state {
        case .receiving where readout.health == "Live":
            let age = readout.source?.observationAgeMilliseconds
            let fresh = age.map { $0 >= 0 && $0 < RigFeedState.maxObservationAge } == true
                || readout.deckReadings.keys.contains { readout.freshReading($0) != nil }
            observeService(state: fresh ? .live : .stale)
        case .receiving, .stale:
            observeService(state: .stale)
        case .unknown, nil:
            observeService(live: false)
        }
    }

    /// Keep reporting observations even when unchanged; silence turns stale.
    func observeService(live: Bool) {
        observeService(state: live ? .live : .down)
    }

    private func observeService(state: RigServiceState) {
        let changed = service != state || serviceState() != state
        service = state
        serviceObservedAt = now()
        if changed {
            recompute()
        }
    }

    /// Sends one note or controller message (`midi.1.note.64`, 0...127) on DJ Rig's own virtual output.
    @discardableResult
    func send(_ address: String, value: Int) -> Bool {
        guard running, let bytes = RigMIDIAddress.bytes(for: address, value: value) else { return false }
        return backend.send(bytes)
    }
}

// MARK: Probing

extension RigPreflightMonitor {
    func tick() {
        guard running else { return }
        recompute()
    }

    private func refresh() {
        guard running else { return }
        sources = backend.sources()
        for role in RigEndpointRole.allCases {
            reconcile(role)
        }
        recompute()
    }

    /// A reconnected device may have a new CoreMIDI ID.
    func selectedID(for role: RigEndpointRole) -> Int32? {
        links[role]?.sourceID ?? selections[role]?.id
    }

    func candidates(for role: RigEndpointRole) -> [RigMIDISource] {
        sources.filter { source in
            source.protectionReason == nil
                && !selections.contains { $0.key != role && $0.value.id == source.id }
        }
    }

    /// The exact ID wins. A name is used only when it names exactly one online, allowed source that no
    /// other role has chosen or attached; same-name twins are never guessed between.
    private func resolve(_ role: RigEndpointRole) -> RigMIDISource? {
        guard let selection = selections[role] else { return nil }
        func usable(_ source: RigMIDISource) -> Bool {
            source.isOnline && source.protectionReason == nil
        }
        if let exact = sources.first(where: { $0.id == selection.id }) {
            return usable(exact) ? exact : nil
        }
        let claimed = Set(
            selections.filter { $0.key != role }.map(\.value.id)
                + links.filter { $0.key != role }.map(\.value.sourceID)
        )
        let named = sources.filter { usable($0) && $0.name == selection.name && !claimed.contains($0.id) }
        return named.count == 1 ? named[0] : nil
    }

    private func reconcile(_ role: RigEndpointRole) {
        var match = resolve(role)
        if let candidate = match, links.contains(where: { $0.key != role && $0.value.sourceID == candidate.id }) {
            match = nil
        }
        if let link = links[role], link.sourceID != match?.id {
            backend.disconnect(link.sourceID)
            links[role] = nil
            departed.insert(role)
            onDeparture?(role)
        }
        guard let match, links[role] == nil else { return }
        serial += 1
        let token = serial
        let connected = backend.connect(match.id) { [weak self] message in
            self?.ingest(role, serial: token, message)
        }
        guard connected else {
            departed.insert(role)
            return
        }
        links[role] = Link(
            sourceID: match.id, serial: token, connectedAt: now(), lastInput: nil,
            returned: departed.remove(role) != nil
        )
    }

    private func ingest(_ role: RigEndpointRole, serial: Int, _ message: RigMIDIMessage) {
        guard running, var link = links[role], link.serial == serial else { return }
        link.lastInput = now()
        links[role] = link
        if let selection = selections[role], settings.lastWorking[role.rawValue] != selection {
            settings.lastWorking[role.rawValue] = selection
            persist()
        }
        recompute()
        onRoleInput?(role, message.address, message.value)
    }

    private func state(of role: RigEndpointRole) -> RigEndpointState {
        guard selections[role] != nil else { return .unselected }
        guard let link = links[role] else { return .disconnected }
        if link.lastInput != nil {
            return .live
        }
        return now().timeIntervalSince(link.connectedAt) >= probeWindow ? .silent : .listening
    }

    private func serviceState() -> RigServiceState {
        guard let observed = serviceObservedAt else { return .unknown }
        if now().timeIntervalSince(observed) > serviceFreshness {
            return .stale
        }
        return service
    }

    private func recompute() {
        var next = RigEndpointRole.allCases.map { role in
            RigPreflightReport.endpointItem(
                role: role, selection: selections[role], state: state(of: role),
                returned: links[role]?.returned ?? false,
                lastWorking: settings.lastWorking[role.rawValue]
            )
        }
        next.append(RigPreflightReport.serviceItem(serviceState()))
        let nextLevel = RigPreflightReport.level(of: next)
        if items != next {
            items = next
        }
        if level != nextLevel {
            level = nextLevel
        }
    }

    // MARK: Persistence

    private func persist() {
        dirty = true
        if !locked {
            flush()
        }
    }

    private func flush() {
        guard dirty, !locked, let store else { return }
        dirty = false
        do {
            try store.save(settings)
        } catch {
            notice = "Could not save input choices: \(error.localizedDescription)"
        }
    }

    private typealias Chosen = [RigEndpointRole: RigEndpointSelection]

    private static func decode(_ raw: [String: RigEndpointSelection]) -> Chosen {
        Dictionary(uniqueKeysWithValues: raw.compactMap { key, value in
            RigEndpointRole(rawValue: key).map { ($0, value) }
        })
    }

    private static func encode(_ selections: Chosen) -> [String: RigEndpointSelection] {
        Dictionary(uniqueKeysWithValues: selections.map { ($0.key.rawValue, $0.value) })
    }
}
