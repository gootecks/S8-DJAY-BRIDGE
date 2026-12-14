import DjaySidebar
import Foundation
import S8Views

/// Live djay through Accessibility. Never prompts for permission: the app asks explicitly
/// elsewhere, and a missing grant only turns linked browsing off. Neither list is ever
/// pressed or loaded; the only write is selecting a row.
final class LiveLinkedSource: LinkedSource, @unchecked Sendable {
    private let sidebar = DjaySidebar(root: LiveRoot())
    private let mainList = DjayMainList(root: LiveRoot())

    func read(_ target: LinkedTarget) -> LinkedReading {
        guard LiveRoot.isTrusted(prompt: false) else { return .unavailable(.noPermission) }
        guard LiveRoot.djayIsRunning() else { return .unavailable(.djayNotRunning) }
        switch target {
        case .sidebar:
            let snapshot = sidebar.snapshot()
            guard snapshot.sidebarOpen else { return .unavailable(.targetClosed) }
            return .snapshot(LinkedSnapshot(sidebar: snapshot))
        case .mainList:
            switch mainList.read() {
            case let .snapshot(snapshot): return .snapshot(LinkedSnapshot(sidebar: snapshot, target: target))
            case .notFound: return .unavailable(.noTrackList)
            case .notFocused: return .unavailable(.listNotFocused)
            }
        case .queue, .match, .liveSearch, .appleMusic, .soundCloud:
            // A table title is not evidence of a live provider, query or system list.
            // Queue and Match are identifiable in the generic sidebar follow only.
            return .unavailable(.unverifiedSource)
        }
    }

    func move(_ target: LinkedTarget, by delta: Int) -> Bool {
        guard LiveRoot.isTrusted(prompt: false) else { return false }
        switch target {
        case .sidebar: return sidebar.moveSelection(by: delta)
        case .mainList: return mainList.moveSelection(by: delta)
        case .queue, .match, .liveSearch, .appleMusic, .soundCloud: return false
        }
    }
}
