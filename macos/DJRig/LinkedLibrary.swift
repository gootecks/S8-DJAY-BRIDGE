import Foundation
import S8Views

/// Optional linked browser that follows djay's sidebar (#155, #90).
///
/// The highlight moves locally on every detent and the list is redrawn from cache at once.
/// djay is only touched off the main actor, one batch at a time: turns that arrive while a
/// batch runs are summed (a reversal cancels), so there is never a round trip per detent.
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
    private var generation = 0
    private var busy = false
    private var readWanted = false
    private var inFlight = 0
    private var queued = 0
    private var cache: LinkedSnapshot?
    private var verified = false
    private var unavailable: LinkedAvailability?
    private var poll: Task<Void, Never>?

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

    /// Idempotent. Shows the cached list at once, then verifies it against djay.
    func open() {
        guard !isOpen else { return }
        isOpen = true
        generation += 1
        verified = false
        resetPending()
        readWanted = true
        publish()
        startPolling()
        pump()
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        generation += 1
        poll?.cancel()
        poll = nil
        resetPending()
        list = Self.closedList(for: target)
    }

    /// Switches what is followed. The old cache is dropped; it described another list.
    func follow(_ newTarget: LinkedTarget) {
        guard newTarget != target else { return }
        let wasOpen = isOpen
        close()
        target = newTarget
        cache = nil
        unavailable = nil
        list = Self.closedList(for: newTarget)
        if wasOpen {
            open()
        }
    }

    /// Moves the local highlight now; djay follows in coalesced batches.
    func move(_ delta: Int) {
        guard isOpen, delta != 0 else { return }
        guard cache != nil, unavailable == nil else {
            readWanted = true
            pump()
            return
        }
        queued = min(max(queued + delta, -Self.maxPending), Self.maxPending)
        publish()
        pump()
    }

    private func resetPending() {
        busy = false
        inFlight = 0
        queued = 0
    }

    private func startPolling() {
        poll?.cancel()
        guard let interval = pollInterval else { return }
        poll = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                guard !Task.isCancelled, let self else { return }
                readWanted = true
                pump()
            }
        }
    }

    private func pump() {
        guard isOpen, !busy, queued != 0 || readWanted else { return }
        busy = true
        inFlight = queued
        queued = 0
        readWanted = false
        let delta = inFlight
        let token = generation
        let target = target
        let source = source
        let scheduler = scheduler
        scheduler.background { [weak self] in
            if delta != 0 {
                source.move(target, by: delta)
            }
            let reading = source.read(target)
            scheduler.main { [weak self] in self?.finish(token, reading) }
        }
    }

    private func finish(_ token: Int, _ reading: LinkedReading) {
        guard token == generation, isOpen else { return }
        busy = false
        inFlight = 0
        switch reading {
        case let .snapshot(snapshot):
            cache = snapshot
            unavailable = nil
            verified = true
        case let .unavailable(reason):
            cache = nil
            unavailable = reason
            verified = false
            queued = 0
        }
        publish()
        pump()
    }

    // MARK: Presentation

    /// Where the highlight is shown: djay's selection plus movement not yet confirmed. Batches
    /// clamp separately because djay clamps each batch.
    private func displayedSelection(_ snapshot: LinkedSnapshot) -> Int? {
        let count = snapshot.rows.count
        guard count > 0 else { return nil }
        var current = snapshot.selected
        for delta in [inFlight, queued] where delta != 0 {
            let base = current ?? (delta > 0 ? -1 : count)
            current = min(max(base + delta, 0), count - 1)
        }
        return current
    }

    private func publish() {
        let next = makeList()
        if next != list {
            list = next
        }
    }

    private func makeList() -> RigList {
        if let reason = unavailable {
            return RigList(source: target.name, rows: [], selection: nil, message: reason.message(for: target))
        }
        guard let snapshot = cache else {
            return RigList(source: target.name, rows: [], selection: nil, message: "Reading the \(target.name)…")
        }
        let count = snapshot.rows.count
        guard count > 0 else {
            return RigList(
                source: snapshot.source, rows: [], selection: nil,
                message: "The \(target.name) list is empty. Browse only."
            )
        }
        let selected = displayedSelection(snapshot)
        let start = selected.map { min(max($0 - visibleRows / 2, 0), max(count - visibleRows, 0)) } ?? 0
        let slice = snapshot.rows[start ..< min(count, start + visibleRows)]
        let rows = slice.enumerated().map { offset, row in
            RigListRow(id: "linked-\(start + offset)", title: row.title, subtitle: row.subtitle)
        }
        return RigList(
            source: snapshot.source, rows: rows, selection: selected.map { $0 - start }, message: status(snapshot)
        )
    }

    private func status(_ snapshot: LinkedSnapshot) -> String {
        let base = "Linked \(target.name), browse only"
        if !verified {
            return "\(base) · cached, checking djay"
        }
        if inFlight != 0 || queued != 0 {
            return "\(base) · highlight ahead of djay"
        }
        return snapshot.selected == nil ? "\(base) · djay has no selection" : "\(base) · matches djay"
    }

    private static func closedList(for target: LinkedTarget) -> RigList {
        RigList(source: target.name, rows: [], selection: nil, message: "Linked browse is off.")
    }
}
