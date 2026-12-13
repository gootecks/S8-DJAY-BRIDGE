import Dispatch
import Foundation

/// The djay list a linked browser follows: the sidebar, or the main library table while it
/// has focus (#155).
enum LinkedTarget: Equatable, Sendable {
    case sidebar
    case mainList

    var name: String {
        switch self {
        case .sidebar: "djay sidebar"
        case .mainList: "djay main list"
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

    func message(for target: LinkedTarget) -> String {
        switch self {
        case .noPermission:
            "Linked browse needs Accessibility access for DJ Rig. Local browse still works."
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
}

enum LinkedReading: Equatable, Sendable {
    case snapshot(LinkedSnapshot)
    case unavailable(LinkedAvailability)
}

/// Reads and moves djay's selection. Called only from the scheduler's background queue, one
/// call at a time. There is deliberately no load or confirm operation.
protocol LinkedSource: AnyObject, Sendable {
    func read(_ target: LinkedTarget) -> LinkedReading
    @discardableResult func move(_ target: LinkedTarget, by delta: Int) -> Bool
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
