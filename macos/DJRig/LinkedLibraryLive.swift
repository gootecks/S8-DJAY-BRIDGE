import AppKit
import ApplicationServices
import CoreFoundation
import DjaySidebar
import Foundation
import S8Views

/// Live djay through Accessibility. Never prompts for permission: the app asks explicitly
/// elsewhere, and a missing grant only turns linked browsing off. Neither list is ever
/// pressed or loaded; the only write is selecting a row.
final class LiveLinkedSource: LinkedSource, @unchecked Sendable {
    private let sidebar = DjaySidebar(root: LiveRoot())
    private let mainList = DjayMainList(root: LiveRoot())
    private var selectionObserver: LiveLinkedSelectionObserver?

    func observeSelection(_ observation: LinkedSelectionObservation?) {
        guard let observation, LiveRoot.isTrusted(), let application = Self.runningApplication() else {
            removeSelectionObserver()
            return
        }
        if selectionObserver?.matches(application, observation) == true {
            return
        }
        removeSelectionObserver()
        selectionObserver = LiveLinkedSelectionObserver(application: application, observation: observation)
    }

    private func removeSelectionObserver() {
        selectionObserver?.unregister()
        selectionObserver = nil
    }

    private static func runningApplication() -> NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first {
            $0.bundleIdentifier == LiveRoot.bundleID || $0.localizedName == "djay Pro"
        }
    }

    func readSelection(_ target: LinkedTarget) -> Int? {
        guard target == .mainList, LiveRoot.isTrusted() else { return nil }
        return mainList.readSelection()
    }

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
            case let .snapshot(snapshot):
                var linked = LinkedSnapshot(sidebar: snapshot, target: target)
                linked.mainListRevision = mainList.revision
                return .snapshot(linked)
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

/// Registers on the AX work queue; the main run loop only delivers wake-ups, with no AX reads.
private final class LiveLinkedSelectionObserver {
    let application: NSRunningApplication
    let observation: LinkedSelectionObservation
    private let observer: AXObserver
    private let element: AXUIElement

    init?(application: NSRunningApplication, observation: LinkedSelectionObservation) {
        let pid = application.processIdentifier
        var result: AXObserver?
        let status = AXObserverCreate(pid, { _, _, _, context in
            guard let context else { return }
            let observation = Unmanaged<LinkedSelectionObservation>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated {
                observation.selectionChanged()
            }
        }, &result)
        guard status == .success, let observer = result else { return nil }
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 1)
        let context = Unmanaged.passUnretained(observation).toOpaque()
        // App-level registration follows tables replaced by djay without resolving their AX nodes.
        guard AXObserverAddNotification(observer, element, kAXSelectedRowsChangedNotification as CFString, context)
            == .success else { return nil }
        self.application = application
        self.observation = observation
        self.observer = observer
        self.element = element
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }

    func matches(_ app: NSRunningApplication, _ session: LinkedSelectionObservation) -> Bool {
        observation === session && !application.isTerminated && application.processIdentifier == app.processIdentifier
    }

    func unregister() {
        AXObserverRemoveNotification(observer, element, kAXSelectedRowsChangedNotification as CFString)
    }

    deinit {
        let runLoop = CFRunLoopGetMain()
        // A delivery could already be on the stack. Keep the refcon alive until the
        // main run loop removes the source, serialized with those deliveries.
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) { [observer, observation] in
            CFRunLoopRemoveSource(runLoop, AXObserverGetRunLoopSource(observer), .commonModes)
            withExtendedLifetime(observation) {}
        }
        CFRunLoopWakeUp(runLoop)
    }
}
