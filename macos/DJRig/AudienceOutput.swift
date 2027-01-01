import AppKit
import CoreGraphics
import SwiftUI

/// Owns the borderless public window and its independent public backdrop and overlay.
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
    private var backdrop = PublicScene.blackout
    private var overlay: NSHostingView<AudienceOverlay>?
    private var overlayModel: AudienceOverlay.Model?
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
        guard let window, let surface = window.contentView as? AudienceBlackView else { return }
        let composed: AudienceComposition?
        let backing: PublicScene
        switch next {
        case let .composition(value):
            composed = value
            backing = value.visual ? .visual : .blackout
        case let .countdown(seconds):
            composed = AudienceComposition(visual: false, track: nil, layout: .fixed, countdown: seconds)
            backing = .blackout
        case let .nowPlaying(track?):
            composed = AudienceComposition(visual: false, track: track, layout: .fixed)
            backing = .blackout
        case .celebration:
            composed = AudienceComposition(visual: false, track: nil, layout: .fixed, celebrating: true)
            backing = .blackout
        default:
            composed = nil
            backing = next
        }
        let withdrew = withdrawOverlay(for: composed)
        let withdrewBackdrop = presentBackdrop(backing, in: surface)
        presentOverlay(composed, in: surface, replacing: withdrew)
        if withdrewBackdrop || withdrew {
            surface.needsDisplay = true
            window.displayIfNeeded()
        }
        recordScene(logKind(for: next, overlay: composed))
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

    private func logKind(for scene: PublicScene, overlay: AudienceComposition?) -> RigRunLog.Scene {
        let clock: RigRunLog.SceneClock? = if overlay?.celebrating == true {
            .celebration
        } else if overlay?.countdown != nil {
            .countdown
        } else {
            nil
        }
        let track = scene.publicTrack
        let nowPlaying = clock != .celebration
            && ((track?.opacity ?? 0) > 0 || track?.companions.contains { $0.opacity > 0 } == true)
        return RigRunLog.Scene(visual: scene.hasVisual ? visualLogKind : nil, clock: clock, nowPlaying: nowPlaying)
    }

    private var visualLogKind: RigRunLog.SceneVisual {
        switch visualSource {
        case .local: .visual
        case .metal: .metal
        case .syphon: .syphon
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
                MainActor.assumeIsolated { self?.handle(spec.reason, for: shown) }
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
        let closing = window
        window = nil
        closing?.contentView = nil
        // A will-close notification already owns the AppKit close operation.
        if reason != .closed {
            closing?.orderOut(nil)
            closing?.close()
        }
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

private extension AudienceOutput {
    func presentBackdrop(_ next: PublicScene, in surface: NSView) -> Bool {
        guard next != backdrop else { return false }
        let changesVisual = (backdrop == .visual) != (next == .visual)
        var withdrew = false
        if changesVisual || next == .blackout || AudienceArtModel.needsBlackout(from: backdrop, to: next) {
            withdrew = host != nil
            host?.removeFromSuperview()
            host = nil
            visuals?.stop()
            visuals = nil
        }
        backdrop = next
        guard next != .blackout else { return withdrew }
        if next == .visual, visualSource != .local {
            visuals = AudienceVisuals(source: visualSource)
        }
        let canvas = PublicCanvas(scene: next, frames: visuals?.frames)
        if let host {
            host.rootView = canvas
        } else {
            let view = NSHostingView(rootView: canvas)
            fit(view, in: surface)
            surface.addSubview(view, positioned: .below, relativeTo: overlay)
            host = view
        }
        return withdrew
    }

    /// Detach public pixels synchronously when permission, content or slot assignment changes.
    /// Keep authorized gain changes in the same host so the overlay's layout state can settle.
    func withdrawOverlay(for next: AudienceComposition?) -> Bool {
        guard let overlay, let before = overlayModel?.composition, before != next else { return false }
        let clockWithdrawn = before.celebrating
            ? next?.celebrating != true : before.countdown != nil && next?.countdown == nil
        let oldDecks = before.celebrating ? [] : before.track?.visibleLayers ?? []
        let newDecks = next?.celebrating == true ? [] : next?.track?.visibleLayers ?? []
        let decksWithdrawn = !oldDecks.isEmpty && (before.layout != next?.layout || oldDecks.contains { layer in
            !newDecks.contains { layer.matchesContent(of: $0) }
        })
        guard next == nil || clockWithdrawn || decksWithdrawn else { return false }
        overlay.removeFromSuperview()
        self.overlay = nil
        overlayModel = nil
        return true
    }

    func presentOverlay(_ next: AudienceComposition?, in surface: NSView, replacing: Bool) {
        guard let next, next != overlayModel?.composition,
              next.celebrating || next.countdown != nil || next.track?.visibleLayers.isEmpty == false
        else { return }
        if let overlayModel {
            overlayModel.composition = next
            return
        }
        let model = AudienceOverlay.Model(next)
        let view = NSHostingView(rootView: AudienceOverlay(model: model))
        fit(view, in: surface)
        surface.addSubview(view)
        if replacing {
            // Resolve the replacement in the same display pass as the removal.
            // In particular, a muted deck must not blank a companion for a frame.
            view.layoutSubtreeIfNeeded()
            view.needsDisplay = true
            view.displayIfNeeded()
        }
        overlay = view
        overlayModel = model
    }

    func fit(_ view: NSView, in surface: NSView) {
        view.frame = surface.bounds
        view.autoresizingMask = [.width, .height]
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
