import AppKit
import SwiftUI

private enum OperatorTargetMarkerKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var operatorTargetMarkers: Bool {
        get { self[OperatorTargetMarkerKey.self] }
        set { self[OperatorTargetMarkerKey.self] = newValue }
    }
}

extension View {
    /// Names a control for accessibility and, in test hosts, for in-window interaction.
    func operatorTarget(_ name: String) -> some View {
        modifier(OperatorTarget(name: name))
    }
}

private struct OperatorTarget: ViewModifier {
    @Environment(\.operatorTargetMarkers) private var showsMarker
    let name: String

    func body(content: Content) -> some View {
        content
            .accessibilityIdentifier(name)
            .background {
                if showsMarker {
                    OperatorTargetMarker(name: name)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }
}

/// Passive native geometry probe for hidden test hosts, where AppKit does not vend an accessibility tree.
private struct OperatorTargetMarker: NSViewRepresentable {
    let name: String

    func makeNSView(context _: Context) -> NSView {
        MarkerView()
    }

    func updateNSView(_ view: NSView, context _: Context) {
        view.identifier = NSUserInterfaceItemIdentifier(name)
    }

    private final class MarkerView: NSView {
        override func hitTest(_: NSPoint) -> NSView? {
            nil
        }
    }
}
