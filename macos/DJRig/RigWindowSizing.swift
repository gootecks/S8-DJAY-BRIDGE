import AppKit
import SwiftUI

@MainActor
final class RigWindowSizing {
    static let fullDefault = NSSize(width: 980, height: 560)
    static let fullMinimum = NSSize(width: 940, height: 540)
    static let compactSize = NSSize(width: 448, height: 320)

    weak var window: NSWindow?
    private var expandedFrame: NSRect?
    private var wantsCompact = false

    func setCompact(_ compact: Bool) {
        wantsCompact = compact
        applyRequestedMode()
    }

    func applyRequestedMode() {
        guard let window, !window.styleMask.contains(.fullScreen) else { return }
        if wantsCompact {
            guard expandedFrame == nil else { return }
            let frame = window.frame
            expandedFrame = frame
            let compactFrame = window.frameRect(forContentRect: NSRect(origin: .zero, size: Self.compactSize))
            let anchored = NSRect(
                x: frame.minX, y: frame.maxY - compactFrame.height,
                width: compactFrame.width, height: compactFrame.height
            )
            window.contentMinSize = Self.compactSize
            window.setFrame(fit(anchored, on: window.screen, minimum: compactFrame.size), display: true)
        } else if let frame = expandedFrame {
            expandedFrame = nil
            window.contentMinSize = Self.fullMinimum
            let minimum = window.frameRect(forContentRect: NSRect(origin: .zero, size: Self.fullMinimum)).size
            let screen = NSScreen.screens.max {
                intersectionArea(frame, $0.frame) < intersectionArea(frame, $1.frame)
            }
            let restoredScreen = screen.flatMap { intersectionArea(frame, $0.frame) > 0 ? $0 : nil }
            window.setFrame(fit(frame, on: restoredScreen ?? window.screen, minimum: minimum), display: true)
        }
    }

    private func fit(_ frame: NSRect, on screen: NSScreen?, minimum: NSSize) -> NSRect {
        guard let visible = (screen ?? NSScreen.main)?.visibleFrame else { return frame }
        let width = max(minimum.width, min(frame.width, visible.width))
        let height = max(minimum.height, min(frame.height, visible.height))
        return NSRect(
            x: max(visible.minX, min(frame.minX, visible.maxX - width)),
            y: min(visible.maxY - height, max(frame.maxY - height, visible.minY)),
            width: width,
            height: height
        )
    }

    private func intersectionArea(_ frame: NSRect, _ screenFrame: NSRect) -> CGFloat {
        let intersection = frame.intersection(screenFrame)
        return intersection.isNull ? 0 : intersection.width * intersection.height
    }
}

private struct RigWindowSizingKey: EnvironmentKey {
    static let defaultValue: RigWindowSizing? = nil
}

extension EnvironmentValues {
    var rigWindowSizing: RigWindowSizing? {
        get { self[RigWindowSizingKey.self] }
        set { self[RigWindowSizingKey.self] = newValue }
    }
}

extension View {
    func rigWindowMode(compact: Bool) -> some View {
        modifier(RigWindowModeModifier(compact: compact))
    }
}

private struct RigWindowModeModifier: ViewModifier {
    @Environment(\.rigWindowSizing) private var sizing
    let compact: Bool

    func body(content: Content) -> some View {
        content.task(id: compact) { @MainActor in
            // Defer AppKit layout until SwiftUI has switched the content. Changed or removed views cancel the task.
            await Task.yield()
            guard !Task.isCancelled else { return }
            sizing?.setCompact(compact)
        }
    }
}
