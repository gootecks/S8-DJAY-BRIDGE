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
                    "Load a track in djay. Already loaded? Set OSC to 127.0.0.1:10000 and restart OSC in djay."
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
