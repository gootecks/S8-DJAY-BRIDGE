import Foundation
import S8Views

/// Optional linked browser that follows djay's sidebar or main list (#155, #90).
///
/// The highlight moves locally and the list is redrawn from cache at once.
/// djay is only touched off the main actor, one batch at a time: turns that arrive while a
/// batch runs update the queued destination instead of making a round trip per turn.
/// Each reading replaces the cache and corrects the highlight; readings from before a
/// `close` or `open` are dropped. This type can browse only: it has no way to load a
/// track, and it never matches rows by title.
@MainActor
final class LinkedLibrary: ObservableObject {
    /// Largest net movement held back for djay; djay clamps at its own row limit anyway.
    static let maxPending = 300

    @Published private(set) var list: RigList

    private let source: LinkedSource
    private let scheduler: LinkedScheduler
    private let visibleRows: Int
    private let pollInterval: TimeInterval?

    private(set) var target: LinkedTarget = .sidebar
    private var isOpen = false
    private var operation: LinkedOperation?
    private var readWanted = false
    private var selectionWanted = false
    private var inFlight = 0
    private var queued = 0
    /// Browse-only cursor for this cache; retained on close but discarded when the results change.
    private var localSelection: Int?
    private var cache: LinkedSnapshot?
    private var verified = false
    private var hasUnreconciledSelection = false
    private var unavailable: LinkedAvailability?
    private var poll: Task<Void, Never>?
    private var observation: LinkedSelectionObservation?
    private var needsObservationStop = false

    private struct Update: Sendable {
        let reading: LinkedReading
        let moved: Bool
        var selectionOnly = false
    }

    init(
        source: LinkedSource = LiveLinkedSource(), scheduler: LinkedScheduler = DispatchLinkedScheduler(),
        visibleRows: Int = 5, pollInterval: TimeInterval? = 1
    ) {
        self.source = source
        self.scheduler = scheduler
        self.visibleRows = max(1, visibleRows)
        self.pollInterval = pollInterval
        list = Self.closedList(for: .sidebar)
    }

    /// Copies only an observed djay selection, never stale or optimistic highlight text.
    var canCopySelection: Bool {
        verified && !hasUnreconciledSelection && operation == nil && inFlight == 0 && queued == 0
            && cache?.selected != nil && (localSelection == nil || localSelection == cache?.selected)
    }

    /// Idempotent. Shows the cached list at once, then verifies it against djay.
    func open() {
        guard !isOpen else { return }
        isOpen = true
        verified = false
        unavailable = nil
        if target.allowsNavigation {
            observation = LinkedSelectionObservation { [weak self] observation in
                guard let self, self.observation === observation, !selectionWanted else { return }
                selectionWanted = true
                if operation == nil {
                    pump()
                }
            }
        }
        startPolling()
        refresh()
    }

    func close() {
        guard isOpen else { return }
        endSession()
        pump()
    }

    private func endSession() {
        isOpen = false
        operation?.cancel()
        poll?.cancel()
        poll = nil
        needsObservationStop = needsObservationStop || observation != nil
        observation = nil
        verified = false
        hasUnreconciledSelection = false
        readWanted = false
        selectionWanted = false
        inFlight = 0
        queued = 0
    }

    /// Switches what is followed. The old cache is dropped; it described another list.
    func follow(_ newTarget: LinkedTarget) {
        guard newTarget != target else { return }
        let wasOpen = isOpen
        if wasOpen {
            endSession()
        }
        target = newTarget
        cache = nil
        localSelection = nil
        unavailable = nil
        if wasOpen {
            open()
        } else {
            publish()
        }
    }

    /// Moves the highlight immediately. Only deliberate navigation on supported targets
    /// may move djay's separate selection.
    func move(_ delta: Int) {
        guard isOpen, delta != 0 else { return }
        guard verified, let cache else {
            refresh()
            return
        }
        let clamped = min(max(delta, -Self.maxPending), Self.maxPending)
        if target.allowsNavigation, cache.allowsNavigation {
            let base = inFlight == 0 ? cache.selected : cache.selection(after: inFlight, from: cache.selected)
            if let base, let next = cache.selection(after: clamped, from: displayedSelection(cache)) {
                // Discard movement past the edge now, so a turn back leaves the edge immediately.
                queued = min(max(next - base, -Self.maxPending), Self.maxPending)
            } else {
                queued = min(max(queued + clamped, -Self.maxPending), Self.maxPending)
            }
            pump()
        } else {
            localSelection = cache.selection(after: clamped, from: localSelection ?? cache.selected)
            publish()
        }
    }

    func refresh() {
        guard isOpen, !readWanted else { return }
        readWanted = true
        pump()
    }

    private func startPolling(afterTurn: Bool = false) {
        poll?.cancel()
        guard let interval = pollInterval else { return }
        poll = Task { @MainActor [weak self] in
            var delay = afterTurn ? min(interval, 0.25) : interval
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                delay = interval
                guard !Task.isCancelled, let self else { return }
                refresh()
            }
        }
    }

    private func pump() {
        if operation == nil {
            if isOpen, queued != 0 || readWanted || selectionWanted {
                startUpdate(for: target)
            } else if needsObservationStop {
                startUpdate(for: nil)
            }
        }
        publish()
    }

    /// Reconcile observation on the same serial lane as AX reads, even when closed.
    private func startUpdate(for target: LinkedTarget?) {
        let operation = LinkedOperation()
        self.operation = operation
        inFlight = queued
        let selectionOnly = target == .mainList && verified && selectionWanted && !readWanted && inFlight == 0
        queued = 0
        readWanted = false
        selectionWanted = false
        let delta = inFlight
        let expected = cache
        let observation = observation
        let source = source
        let scheduler = scheduler
        scheduler.background { [weak self] in
            if operation.isActive {
                source.observeSelection(observation)
            }
            let update: Update? = target.flatMap { target in
                guard selectionOnly, operation.isActive, let expected,
                      let index = source.readSelection(target), expected.rows.indices.contains(index)
                else {
                    return Self.read(source, target: target, operation: operation, expected: expected, delta: delta)
                }
                let snapshot = LinkedSnapshot(
                    source: expected.source, rows: expected.rows, selected: index, context: expected.context,
                    mainListRevision: expected.mainListRevision
                )
                return Update(reading: .snapshot(snapshot), moved: false, selectionOnly: true)
            }
            scheduler.main { [weak self] in self?.finish(operation, update) }
        }
    }

    private nonisolated static func read(
        _ source: LinkedSource, target: LinkedTarget, operation: LinkedOperation, expected: LinkedSnapshot?, delta: Int
    ) -> Update? {
        guard operation.isActive else { return nil }
        let before = source.read(target)
        // A turn belongs to one observed wire list and selection, not a matching row title
        // or the old index in whatever table happens to have focus now.
        guard delta != 0, let expected, before == .snapshot(expected), operation.isActive else {
            return Update(reading: before, moved: false)
        }
        let moved = source.move(target, by: delta)
        guard operation.isActive else { return nil }
        return Update(reading: source.read(target), moved: moved)
    }

    private func finish(_ completed: LinkedOperation, _ update: Update?) {
        operation = nil
        defer { pump() }
        guard completed.isActive else { return }
        needsObservationStop = false
        guard isOpen, let update else { return }
        let previous = cache
        let delta = inFlight
        inFlight = 0
        switch update.reading {
        case let .snapshot(snapshot):
            if let previous {
                let sameResults = update.selectionOnly || previous.sameResults(as: snapshot)
                if !sameResults || !Self.confirmed(update, delta: delta, from: previous, to: snapshot) {
                    localSelection = nil
                    queued = 0
                }
            }
            hasUnreconciledSelection = update.selectionOnly
            // An index check may be correct even while the surrounding results have changed.
            // Validate the entire list after a burst before making any row actionable.
            if hasUnreconciledSelection {
                startPolling(afterTurn: true)
            }
            cache = snapshot
            unavailable = nil
            verified = true
        case let .unavailable(reason):
            cache = nil
            unavailable = reason
            verified = false
            hasUnreconciledSelection = false
            localSelection = nil
            queued = 0
        }
    }

    private static func confirmed(
        _ update: Update, delta: Int, from old: LinkedSnapshot, to new: LinkedSnapshot
    ) -> Bool {
        if delta == 0 {
            return old.selected == new.selected
        }
        return update.moved && old.selection(after: delta, from: old.selected) == new.selected
    }
}

// MARK: - Presentation

extension LinkedLibrary {
    /// Where the highlight is shown: djay's selection plus movement not yet confirmed. Batches
    /// clamp separately because djay clamps each batch.
    private func displayedSelection(_ snapshot: LinkedSnapshot) -> Int? {
        var current = localSelection ?? snapshot.selected
        if inFlight != 0 {
            current = snapshot.selection(after: inFlight, from: current)
        }
        return queued == 0 ? current : snapshot.selection(after: queued, from: current)
    }

    private func publish() {
        let next = makeList()
        if next != list {
            list = next
        }
    }

    private func makeList() -> RigList {
        guard isOpen else { return Self.closedList(for: target) }
        if let reason = unavailable {
            return RigList(source: target.name, rows: [], selection: nil, message: reason.message(for: target))
        }
        guard let snapshot = cache else {
            return RigList(source: target.name, rows: [], selection: nil, message: "Reading the \(target.name)…")
        }
        let count = snapshot.rows.count
        guard count > 0 else {
            return RigList(source: snapshot.source, rows: [], selection: nil, message: "\(status(snapshot)) · empty")
        }
        let selected = displayedSelection(snapshot)
        let start = selected.map { min(max($0 - visibleRows / 2, 0), max(count - visibleRows, 0)) } ?? 0
        let slice = snapshot.rows[start ..< min(count, start + visibleRows)]
        let rows = slice.enumerated().map { offset, row in
            let index = start + offset
            let selectedInDjay = verified && !hasUnreconciledSelection && index == snapshot.selected
            let detail = selectedInDjay ? "DJAY · \(row.subtitle)" : row.subtitle
            return RigListRow(id: "linked-\(index)", title: row.title, subtitle: detail)
        }
        return RigList(
            source: snapshot.source, rows: rows, selection: selected.map { $0 - start }, message: status(snapshot)
        )
    }

    private func status(_ snapshot: LinkedSnapshot) -> String {
        let base = "Linked \(target.name), browse only"
        if !verified || hasUnreconciledSelection {
            return "\(base) · stale cache, checking djay"
        }
        if inFlight != 0 || queued != 0 {
            return "\(base) · local highlight pending"
        }
        if let localSelection, localSelection != snapshot.selected {
            return "\(base) · local highlight only"
        }
        return snapshot.selected == nil ? "\(base) · djay has no selection" : "\(base) · matches djay"
    }

    private static func closedList(for target: LinkedTarget) -> RigList {
        RigList(source: target.name, rows: [], selection: nil, message: "Linked browse is off.")
    }
}
