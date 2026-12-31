import AppKit
import CoreGraphics
import SwiftUI

/// Owns the borderless public window. It shows only black or `PublicCanvas`; on any loss it blanks
/// and closes rather than letting the surface migrate to the primary display.
@MainActor
final class AudienceOutput: ObservableObject {
    @Published private(set) var active = false
    @Published private(set) var isPreview = false
    @Published private var setup = AudienceDisplayPolicy.Setup()
    @Published private(set) var status = "Audience output is off."
    var destinations: [AudienceDestination] {
        setup.destinations
    }

    var setupIssue: AudienceRejection? {
        setup.issue
    }

    var onLoss: (() -> Void)?
    @Published var visualSource: AudienceVisualSource = .local
    private(set) var visuals: AudienceVisuals?

    private var window: NSWindow?
    private var host: NSHostingView<PublicCanvas>?
    private var target: UInt32?
    private var loggedScene: RigRunLog.Scene?
    private var observers: [NSObjectProtocol] = []
    private var sleepObserver: NSObjectProtocol?
    private let displaySnapshot: @MainActor () -> [AudienceDisplay]
    private let previewScreen: @MainActor () -> NSScreen?
    private let orderWindow: @MainActor (NSWindow) -> Void

    init(
        displaySnapshot: @escaping @MainActor () -> [AudienceDisplay] = { AudienceOutput.liveDisplays() },
        previewScreen: @escaping @MainActor () -> NSScreen? = { NSScreen.screens.first },
        orderWindow: @escaping @MainActor (NSWindow) -> Void = { $0.orderFrontRegardless() }
    ) {
        self.displaySnapshot = displaySnapshot
        self.previewScreen = previewScreen
        self.orderWindow = orderWindow
        refreshDestinations()
    }

    /// `nil` opens a small Mac-only preview; a display id must be a safe, non-mirrored secondary.
    func open(display: UInt32?) {
        if active {
            close()
        }
        let policy = AudienceDisplayPolicy(displaySnapshot())
        setup = policy.setup()
        if let display {
            switch policy.validate(display) {
            case let .rejected(reason):
                status = reason.message
            case let .safe(destination):
                guard let screen = Self.screen(for: destination.id) else {
                    status = AudienceRejection.missing.message
                    return
                }
                show(frame: screen.frame, screen: screen, venue: true)
                target = destination.id
                status = "Live on \(destination.name)."
            }
        } else {
            guard let screen = previewScreen() else {
                status = "No screen is available for Preview on Mac."
                return
            }
            let size = NSSize(width: 640, height: 360)
            let origin = NSPoint(x: screen.frame.minX + 40, y: screen.frame.minY + 40)
            show(frame: NSRect(origin: origin, size: size), screen: screen, venue: false)
            isPreview = true
            status = "Preview on this Mac only. Nothing is going to a venue display."
        }
    }

    func present(_ next: PublicScene) {
        guard let window else { return }
        // A new host owns a new mailbox. Never let an old SwiftUI refresh
        // closure carry a producer across a cut, scene change or re-arm.
        if next == .blackout || (next != .visual && visuals != nil) {
            visuals?.stop()
            visuals = nil
            guard host != nil else { return }
            // Remove the renderer from the window. A cut cannot wait for SwiftUI to
            // observe a scene change or for an in-flight frame to be discarded.
            window.contentView = AudienceBlackView()
            window.displayIfNeeded()
            host = nil
        }
        guard next != .blackout else {
            recordScene(.blackout)
            return
        }
        if next == .visual, visualSource != .local {
            guard visuals == nil else { return }
            let feed = AudienceVisuals(source: visualSource)
            visuals = feed
            let view = NSHostingView(rootView: PublicCanvas(scene: next, frames: feed.frames))
            host = view
            window.contentView = view
        } else if let host {
            host.rootView = PublicCanvas(scene: next)
        } else {
            let view = NSHostingView(rootView: PublicCanvas(scene: next))
            host = view
            window.contentView = view
        }
        recordScene(logKind(for: next))
    }

    /// Close on the caller's behalf without invoking the output's loss callback.
    func close(reason: RigRunLog.CloseReason = .operatorStop) {
        teardown(reason: reason, notify: false, message: "Audience output is off.")
    }

    func refreshDestinations() {
        setup = AudienceDisplayPolicy(displaySnapshot()).setup()
    }

    func relayDisplay(_ id: UInt32) -> AudienceDestination? {
        let destinations = AudienceDisplayPolicy(displaySnapshot()).setup().destinations
        guard let selected = destinations.first(where: { $0.id == id }),
              destinations.filter({ $0.name.caseInsensitiveCompare(selected.name) == .orderedSame }).count == 1
        else { return nil }
        return selected
    }

    private func show(frame: NSRect, screen: NSScreen, venue: Bool) {
        let newWindow = NSWindow(
            contentRect: frame, styleMask: [.borderless],
            backing: .buffered, defer: false, screen: screen
        )
        newWindow.isReleasedWhenClosed = false
        newWindow.backgroundColor = .black
        newWindow.isOpaque = true
        newWindow.hasShadow = false
        if venue {
            newWindow.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            newWindow.level = .screenSaver
        } else {
            newWindow.collectionBehavior = [.fullScreenNone, .ignoresCycle]
        }
        let blackView = AudienceBlackView()
        newWindow.contentView = blackView
        newWindow.setFrame(frame, display: true)
        orderWindow(newWindow)
        window = newWindow
        active = true
        observe(newWindow)
        recordOpen(blackView, on: newWindow.screen ?? screen, preview: !venue)
    }

    private func recordOpen(_ view: NSView, on screen: NSScreen, preview: Bool) {
        let pixels = view.convertToBacking(view.bounds).integral.size
        let refreshRate = Self.displayID(screen).flatMap(CGDisplayCopyDisplayMode)?.refreshRate ?? 0
        RigRunLog.shared.record(.opened(
            preview: preview, width: Int(pixels.width), height: Int(pixels.height),
            hertz: Int(refreshRate.rounded())
        ))
        recordScene(.blackout)
    }

    private func recordScene(_ kind: RigRunLog.Scene) {
        guard loggedScene != kind else { return }
        loggedScene = kind
        RigRunLog.shared.record(.scene(kind))
    }

    private func logKind(for scene: PublicScene) -> RigRunLog.Scene {
        switch scene {
        case .blackout: .blackout
        case .nowPlaying: .nowPlaying
        case .countdown: .countdown
        case .celebration: .celebration
        case .visual:
            switch visualSource {
            case .local: .visual
            case .metal: .metal
            case .syphon: .syphon
            }
        }
    }

    private func observe(_ shown: NSWindow) {
        let center = NotificationCenter.default
        let specs = [
            ObserverSpec(name: NSApplication.didChangeScreenParametersNotification, object: nil, reason: .topology),
            ObserverSpec(name: NSApplication.willTerminateNotification, object: nil, reason: .quit),
            ObserverSpec(name: NSWindow.willCloseNotification, object: shown, reason: .closed)
        ]
        observers = specs.map { spec in
            center.addObserver(forName: spec.name, object: spec.object, queue: .main) { [weak self, weak shown] _ in
                switch spec.reason {
                case .closed:
                    // Let the originating close finish before teardown tries to close the window.
                    Task { @MainActor in self?.handle(spec.reason, for: shown) }
                default:
                    MainActor.assumeIsolated { self?.handle(spec.reason, for: shown) }
                }
            }
        }
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self, weak shown] _ in
            MainActor.assumeIsolated { self?.handle(.sleep, for: shown) }
        }
    }

    private struct ObserverSpec {
        let name: Notification.Name
        let object: AnyObject?
        let reason: Reason
    }

    private enum Reason {
        case topology, quit, closed, sleep
    }

    /// The window must still sit on the chosen, still-safe display and cover it exactly.
    private func stillCovers(_ display: UInt32, policy: AudienceDisplayPolicy) -> Bool {
        guard case .safe = policy.validate(display),
              let screen = Self.screen(for: display), let current = window?.screen else { return false }
        return Self.displayID(current) == display && window?.frame == screen.frame
    }

    private func handle(_ reason: Reason, for shown: NSWindow?) {
        // A queued close for a retired window must not disarm its replacement.
        guard active, let shown, window === shown else { return }
        switch reason {
        case .topology:
            let policy = AudienceDisplayPolicy(displaySnapshot())
            setup = policy.setup()
            guard let display = target, !stillCovers(display, policy: policy) else { return }
            teardown(reason: .topology, notify: true, message: "Display lost; audience output closed.")
        case .quit:
            teardown(reason: .quit, notify: true, message: "Audience output is off.")
        case .closed:
            teardown(reason: .closed, notify: true, message: "Audience window closed.")
        case .sleep:
            teardown(reason: .sleep, notify: true, message: "Mac sleeping; audience output closed.")
        }
    }

    private func teardown(reason: RigRunLog.CloseReason, notify: Bool, message: String) {
        for token in observers {
            NotificationCenter.default.removeObserver(token)
        }
        observers = []
        if let sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver)
            self.sleepObserver = nil
        }
        present(.blackout)
        visualSource = .local
        window?.orderOut(nil)
        window?.contentView = nil
        window?.close()
        window = nil
        target = nil
        let wasActive = active
        active = false
        isPreview = false
        status = message
        if wasActive {
            RigRunLog.shared.record(.closed(reason))
            loggedScene = nil
            if notify {
                onLoss?()
            }
        }
    }

    private nonisolated static func displayID(_ screen: NSScreen) -> UInt32? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    private static func screen(for display: UInt32) -> NSScreen? {
        NSScreen.screens.first { displayID($0) == display }
    }

    private static func liveDisplays() -> [AudienceDisplay] {
        NSScreen.screens.compactMap { screen in
            guard let display = displayID(screen) else { return nil }
            return AudienceDisplay(
                id: display, name: screen.localizedName,
                isMain: CGDisplayIsMain(display) != 0,
                isMirrored: CGDisplayIsInMirrorSet(display) != 0
                    || CGDisplayMirrorsDisplay(display) != kCGNullDirectDisplay,
                isAsleep: CGDisplayIsAsleep(display) != 0
            )
        }
    }
}

/// An opaque public surface independent of SwiftUI and the asynchronous renderer.
private final class AudienceBlackView: NSView {
    override var isOpaque: Bool {
        true
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        NSBezierPath.fill(dirtyRect)
    }
}
