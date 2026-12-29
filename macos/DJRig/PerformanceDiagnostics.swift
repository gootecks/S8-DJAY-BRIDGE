import SwiftUI

@MainActor
struct PerformanceDiagnostics: View {
    @ObservedObject var model: RigModel
    @ObservedObject var hardware: RigHardware
    let openSetup: (PerformanceTab) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Diagnostics")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 12)
                if model.isLocked || hardware.needsRecovery {
                    Button("Open Setup…") { openSetup(.devices) }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    hardwareDetails
                    ServiceView(service: model.service, model: model, compact: true)
                    SessionDetails(store: model.sessionDetails, compact: true)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(width: 390, height: 420)
    }

    private var hardwareDetails: some View {
        RigSection("Kontrol S8") {
            Text(hardware.status)
                .fontWeight(.medium)
                .textSelection(.enabled)
            if let failure = hardware.failure, failure != hardware.status {
                Label {
                    Text(failure).textSelection(.enabled)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
            }
            if model.panels.readout.isServiceConnected, let guidance = model.lockedGuidance {
                Label(guidance, systemImage: "lock.fill").foregroundStyle(.secondary)
            }
            if hardware.isIdle, !hardware.needsRecovery {
                DisclosureGroup("Controller Editor before starting") {
                    Text("With NIHardwareAgent running, confirm the normal S8 labels in Controller Editor, "
                        + "save your changes, and quit Controller Editor before choosing Start S8.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 6)
                }
            } else {
                Text("Keep Controller Editor closed until NIHardwareAgent is restored. "
                    + "If the S8 is dark or unresponsive, stop DJ Rig. Do not change modes.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.callout)
    }
}
