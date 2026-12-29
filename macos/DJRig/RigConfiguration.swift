import SwiftUI

@MainActor
struct RigConfiguration: View {
    @ObservedObject var model: RigModel
    @ObservedObject private var hardware: RigHardware
    let openSetup: (PerformanceTab) -> Void

    init(model: RigModel, openSetup: @escaping (PerformanceTab) -> Void) {
        self.model = model
        hardware = model.hardware
        self.openSetup = openSetup
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let guidance = model.lockedGuidance {
                Label(guidance, systemImage: "lock.fill")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            RigSection("S8 Bridge", systemImage: "slider.horizontal.3") {
                bridgePreset
                if !hardware.isIdle {
                    Text("Stop the S8 to change its bridge preset.")
                        .font(.callout)
                }
                Text("Applies at Start S8. Select the matching mapping in djay.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            BrowseRoutingPicker(model: model, workspace: model.workspace)
            RigSection("Controls and mapping") {
                setupLink("Panel buttons and other controls", button: "Assignments…", tab: .assignments)
                Divider()
                setupLink("Installed MIDI mapping and its assignments", button: "djay Mapping…", tab: .mapping)
            }
        }
    }

    private var bridgePreset: some View {
        HStack(spacing: 12) {
            Text("Bridge preset").accessibilityHidden(true)
            Spacer(minLength: 0)
            Picker("Bridge preset", selection: Binding(
                get: { model.layout }, set: { model.chooseLayout($0) }
            )) {
                ForEach(RigLayout.allCases, id: \.self) { layout in
                    Text(layout.name).tag(layout)
                }
            }
            .labelsHidden()
            .fixedSize()
            .disabled(!model.canChangeLayout)
        }
    }

    private func setupLink(_ description: String, button: String, tab: PerformanceTab) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(description)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(button) { openSetup(tab) }
                .fixedSize()
        }
    }
}
