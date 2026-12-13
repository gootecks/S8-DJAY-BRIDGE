import SwiftUI

@MainActor
struct ServiceView: View {
    @ObservedObject var service: RigService
    let connected: Bool
    let hasLiveData: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("djaykit service").font(.subheadline.weight(.semibold))
            Text(connected ? "Connection: Connected" : "Connection: Not connected")
                .font(.callout.weight(.semibold))
            Text(service.status).font(.callout).foregroundStyle(.secondary)
            if connected, !hasLiveData {
                Text(
                    "No fresh deck data. Set djay's OSC to 127.0.0.1:10000, then stop and start OSC so it "
                        + "resends loaded tracks. Wait for fresh metadata; don't reload a playing deck."
                )
                .font(.callout)
                .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
    }
}
