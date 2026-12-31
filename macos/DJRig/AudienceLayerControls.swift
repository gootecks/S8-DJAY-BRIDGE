import SwiftUI

/// Private controls for what is enabled, independent of what the audience can see.
struct AudienceLayerControls: View {
    @ObservedObject var manager: AudienceManager

    var body: some View {
        RigSection("Audience layers", systemImage: "square.3.layers.3d") {
            HStack(alignment: .top, spacing: 8) {
                layerSwitch("Visual", .visual, id: "visual", help: "Show a visual behind other visible layers.")
                layerSwitch("Countdown", .countdown, id: "countdown", help: "Show the countdown when it is due.")
                layerSwitch(
                    "Now Playing", .nowPlaying, id: "nowPlaying",
                    help: "Show eligible track fields. Turning on this layer does not grant title or artist sharing."
                )
            }
            .disabled(!manager.armed)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Audience layers")
            Text(
                manager.armed
                    ? "All layers off keeps output black. Switches remain available under Performance Lock."
                    : "Arm a display or open Preview on Mac to enable layers."
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func layerSwitch(_ title: String, _ layer: AudienceLayers, id: String, help: String) -> some View {
        let enabled = manager.layers.contains(layer)
        let status = AudienceSceneStatus.layerLabel(layer, for: manager)
        return VStack(spacing: 4) {
            Toggle(title, isOn: Binding(
                get: { manager.layers.contains(layer) },
                set: { manager.setLayer(layer, enabled: $0) }
            ))
            .toggleStyle(LayerCheckStyle(isOn: enabled, status: status))
            .help(help)
            .operatorTarget("audience.layer.\(id)")
            Text(status)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity)
    }

    /// Draw the check from model state so window snapshots do not depend on native switch animation.
    private struct LayerCheckStyle: ToggleStyle {
        let isOn: Bool
        let status: String

        func makeBody(configuration: Configuration) -> some View {
            Button {
                configuration.isOn.toggle()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: isOn ? "checkmark.square.fill" : "square")
                        .foregroundStyle(isOn ? Color.accentColor : Color.secondary)
                        .accessibilityHidden(true)
                    configuration.label
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .frame(maxWidth: .infinity, minHeight: 24)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityRepresentation {
                Toggle(isOn: configuration.$isOn) {
                    configuration.label
                }
                .toggleStyle(.checkbox)
                .accessibilityValue(Text(status))
            }
        }
    }
}
