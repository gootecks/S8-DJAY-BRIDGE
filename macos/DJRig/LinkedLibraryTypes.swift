import Dispatch
import Foundation

/// A view to follow, never an instruction to switch tabs, providers or queries in djay.
enum LinkedTarget: Hashable, CaseIterable, Sendable {
    case sidebar, mainList, queue, match, liveSearch, appleMusic, soundCloud

    static var choices: [Self] {
        allCases
    }

    var allowsNavigation: Bool {
        self == .sidebar || self == .mainList
    }

    var name: String {
        switch self {
        case .sidebar: "djay sidebar"
        case .mainList: "djay main list"
        case .queue: "Queue"
        case .match: "Match"
        case .liveSearch: "Live Search"
        case .appleMusic: "Apple Music"
        case .soundCloud: "SoundCloud"
        }
    }
}

/// Why a linked list cannot be shown. Each case degrades browsing only, never playback.
enum LinkedAvailability: Equatable, Sendable {
    case noPermission
    case djayNotRunning
    case targetClosed
    case unsupportedTarget
    case noTrackList
    case listNotFocused
    case unverifiedSource

    func message(for target: LinkedTarget) -> String {
        switch self {
        case .noPermission:
            if #available(macOS 27, *) {
                "Allow djay Pro for DJ Rig in System & App Protection Override > Choose Apps. Local browse still works."
            } else {
                "Give DJ Rig Accessibility access to control djay Pro. Local browse still works."
            }
        case .djayNotRunning:
            "djay is not running. Linked browse is off."
        case .targetClosed:
            "The \(target.name) is closed. Open it in djay to link."
        case .unsupportedTarget:
            "Linking the \(target.name) is not supported yet. Use the djay sidebar."
        case .noTrackList:
            "No track list found in the \(target.name). Open a library in djay."
        case .listNotFocused:
            "Click the \(target.name) in djay to focus it. Browse only until then."
        case .unverifiedSource:
            if target == .queue || target == .match {
                "\(target.name) is unavailable as a focused list. Open it in djay and follow Sidebar."
            } else {
                "\(target.name) is unavailable: DJ Rig cannot verify that source in a focused djay list."
            }
        }
    }
}

/// One selectable djay row. There is no stable djay identity for a row, so none is claimed:
/// a row is only its position in the reading it came from.
struct LinkedRow: Equatable, Sendable {
    let title: String
    let subtitle: String
}

/// Selectable rows only, in djay order, with djay's own selection as an index into `rows`.
struct LinkedSnapshot: Equatable, Sendable {
    let source: String
    let rows: [LinkedRow]
    let selected: Int?
    /// AX tab and subtab identity, separate from a user-editable list title.
    var context: [String] = []
    /// Main-list AX table and ordered row handles can change without changing any visible text.
    var mainListRevision: UUID?

    /// The current Queue and Match results can change asynchronously underneath AX.
    var allowsNavigation: Bool {
        context.first != "queue" && context.first != "match"
    }

    func sameResults(as other: Self) -> Bool {
        source == other.source && context == other.context && mainListRevision == other.mainListRevision
            && rows == other.rows
    }

    func selection(after delta: Int, from selection: Int?) -> Int? {
        guard !rows.isEmpty else { return nil }
        return min(max((selection ?? (delta > 0 ? -1 : rows.count)) + delta, 0), rows.count - 1)
    }
}

enum LinkedReading: Equatable, Sendable {
    case snapshot(LinkedSnapshot)
    case unavailable(LinkedAvailability)
}

/// Identifies one open target. Notifications are only a wake-up; rows and selection are
/// still taken from the next validated snapshot, never from the notification itself.
final class LinkedSelectionObservation: Sendable {
    private let onChange: @MainActor @Sendable (LinkedSelectionObservation) -> Void

    init(onChange: @escaping @MainActor @Sendable (LinkedSelectionObservation) -> Void) {
        self.onChange = onChange
    }

    @MainActor func selectionChanged() {
        onChange(self)
    }
}

/// Reads, observes and moves djay's selection. Called only from the scheduler's
/// background queue, one call at a time. There is deliberately no load or confirm operation.
protocol LinkedSource: AnyObject, Sendable {
    /// Reconcile the observer with the current djay process, or stop observing for nil.
    func observeSelection(_ observation: LinkedSelectionObservation?)
    /// An observed index in the last full reading, or nil if it cannot be verified cheaply.
    func readSelection(_ target: LinkedTarget) -> Int?
    func read(_ target: LinkedTarget) -> LinkedReading
    /// Main-list moves must still match the last full reading at the write boundary.
    @discardableResult func move(_ target: LinkedTarget, by delta: Int) -> Bool
}

extension LinkedSource {
    func observeSelection(_: LinkedSelectionObservation?) {}

    func readSelection(_: LinkedTarget) -> Int? {
        nil
    }
}

/// Invalidates queued work without waiting for a slow AX read on the main actor.
final class LinkedOperation: @unchecked Sendable {
    private let lock = NSLock()
    private var active = true

    var isActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return active
    }

    func cancel() {
        lock.lock()
        defer { lock.unlock() }
        active = false
    }
}

/// Runs source calls off the main actor and hands results back to it.
protocol LinkedScheduler: AnyObject, Sendable {
    func background(_ job: @escaping @Sendable () -> Void)
    func main(_ job: @escaping @MainActor @Sendable () -> Void)
}

final class DispatchLinkedScheduler: LinkedScheduler, @unchecked Sendable {
    private let queue = DispatchQueue(label: "djrig.linked-library", qos: .userInitiated)

    func background(_ job: @escaping @Sendable () -> Void) {
        queue.async(execute: job)
    }

    func main(_ job: @escaping @MainActor @Sendable () -> Void) {
        Task { @MainActor in job() }
    }
}
