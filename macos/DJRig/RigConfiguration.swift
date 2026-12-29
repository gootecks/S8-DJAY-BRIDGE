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
        VStack(alignment: .leading, spacing: 16) {
            Text("Rig Configuration").font(.title2.weight(.semibold))
            if let guidance = model.lockedGuidance {
                Label(guidance, systemImage: "lock.fill")
                    .foregroundStyle(.secondary)
            }
            GroupBox("S8 Bridge") {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("Bridge preset", selection: Binding(
                        get: { model.layout }, set: { model.chooseLayout($0) }
                    )) {
                        ForEach(RigLayout.allCases, id: \.self) { layout in
                            Text(layout.name).tag(layout)
                        }
                    }
                    .fixedSize()
                    .disabled(!model.canChangeLayout)
                    Text("Applies at Start S8. Choose its matching mapping separately in djay.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    if !hardware.isIdle {
                        Text("Stop the S8 to change its bridge preset.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            GroupBox("Control Routing") {
                VStack(alignment: .leading, spacing: 8) {
                    BrowseRoutingPicker(model: model, workspace: model.workspace)
                    Button("Assignments…") { openSetup(.assignments) }
                        .help("Configure the panel buttons and other controls")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            GroupBox("Mapping") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Review the installed djay mapping and its assignments.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button("djay Mapping…") { openSetup(.mapping) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
