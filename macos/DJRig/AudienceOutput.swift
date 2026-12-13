import AppKit
import CoreGraphics
import SwiftUI

/// Owns the borderless public window. It hosts only `PublicCanvas`; on any loss it blanks and closes
/// rather than letting the surface migrate to the primary display. Nothing here reconnects automatically.
@MainActor
final class AudienceOutput: ObservableObject {
    @Published private(set) var active = false
    @Published private(set) var isPreview = false
    @Published private(set) var destinations: [AudienceDestination] = []
    @Published private(set) var status = "Audience output is off."
    var onLoss: (() -> Void)?

    private var window: NSWindow?
    private var host: NSHostingView<PublicCanvas>?
    private var target: UInt32?
    private var scene = PublicScene.blackout
    private var observers: [NSObjectProtocol] = []

    init() {
        refreshDestinations()
    }

    /// `nil` opens a small Mac-only preview; a display id must be a safe, non-mirrored secondary.
    func open(display: UInt32?) {
        if active {
            close()
        }
        let displays = Self.liveDisplays()
        destinations = AudienceDisplayPolicy.destinations(displays)
        if let display {
            switch AudienceDisplayPolicy.validate(display, in: displays) {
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
            guard let screen = NSScreen.screens.first else { return }
            let size = NSSize(width: 640, height: 360)
            let origin = NSPoint(x: screen.frame.minX + 40, y: screen.frame.minY + 40)
            show(frame: NSRect(origin: origin, size: size), screen: screen, venue: false)
            isPreview = true
            status = "Preview on this Mac only. Nothing is going to a venue display."
        }
    }

    func present(_ next: PublicScene) {
        scene = next
        host?.rootView = PublicCanvas(scene: next)
    }

    /// Operator-initiated close; does not report a loss.
    func close() {
        teardown(notify: false, message: "Audience output is off.")
    }

    func refreshDestinations() {
        destinations = AudienceDisplayPolicy.destinations(Self.liveDisplays())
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
        let view = NSHostingView(rootView: PublicCanvas(scene: scene))
        newWindow.contentView = view
        newWindow.setFrame(frame, display: true)
        newWindow.orderFrontRegardless()
        window = newWindow
        host = view
        active = true
        observe(newWindow)
    }

    private func observe(_ shown: NSWindow) {
        let center = NotificationCenter.default
        let specs = [
            ObserverSpec(name: NSApplication.didChangeScreenParametersNotification, object: nil, reason: .topology),
            ObserverSpec(name: NSApplication.willTerminateNotification, object: nil, reason: .quit),
            ObserverSpec(name: NSWindow.willCloseNotification, object: shown, reason: .closed)
        ]
        observers = specs.map { spec in
            center.addObserver(forName: spec.name, object: spec.object, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.handle(spec.reason) }
            }
        }
    }

    private struct ObserverSpec {
        let name: Notification.Name
        let object: AnyObject?
        let reason: Reason
    }

    private enum Reason {
        case topology, quit, closed
    }

    /// The window must still sit on the chosen, still-safe display and cover it exactly.
    private func stillCovers(_ display: UInt32) -> Bool {
        guard case .safe = AudienceDisplayPolicy.validate(display, in: Self.liveDisplays()),
              let screen = Self.screen(for: display), let current = window?.screen else { return false }
        return Self.displayID(current) == display && window?.frame == screen.frame
    }

    private func handle(_ reason: Reason) {
        guard active else { return }
        switch reason {
        case .topology:
            refreshDestinations()
            guard let display = target, !stillCovers(display) else { return }
            teardown(notify: true, message: "Display lost; audience output closed.")
        case .quit:
            teardown(notify: false, message: "Audience output is off.")
        case .closed:
            teardown(notify: true, message: "Audience window closed.")
        }
    }

    private func teardown(notify: Bool, message: String) {
        for token in observers {
            NotificationCenter.default.removeObserver(token)
        }
        observers = []
        host?.rootView = PublicCanvas(scene: .blackout)
        window?.orderOut(nil)
        window?.contentView = nil
        window?.close()
        window = nil
        host = nil
        target = nil
        scene = .blackout
        let wasActive = active
        active = false
        isPreview = false
        status = message
        if notify, wasActive {
            onLoss?()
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
