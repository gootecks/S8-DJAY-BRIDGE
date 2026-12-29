import SwiftUI

@MainActor
struct PerformanceDiagnostics: View {
    @ObservedObject var model: RigModel
    @ObservedObject var hardware: RigHardware
    let openSetup: (PerformanceTab) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Session Details").font(.headline)
                hardwareDetails
                Divider()
                ServiceView(service: model.service, model: model)
                PerformanceServiceRetry(model: model)
                Divider()
                SessionDetails(store: model.sessionDetails)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 390, height: 340)
    }

    private var hardwareDetails: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Kontrol S8").font(.subheadline.weight(.semibold))
            Text(hardware.status).textSelection(.enabled)
            if hardware.isIdle, !hardware.needsRecovery {
                Text("With NIHardwareAgent running, confirm the normal S8 labels in Controller Editor, "
                    + "save your changes, and quit Controller Editor before choosing Start S8.")
                    .foregroundStyle(.secondary)
            } else {
                Text("Keep Controller Editor closed until NIHardwareAgent is restored. "
                    + "If the S8 is dark or unresponsive, stop DJ Rig. Do not change modes.")
                    .foregroundStyle(.secondary)
            }
            if let guidance = model.lockedGuidance {
                Text(guidance).foregroundStyle(.secondary)
                Button("Open Setup…") { openSetup(.devices) }
            }
        }
        .font(.callout)
    }
}
