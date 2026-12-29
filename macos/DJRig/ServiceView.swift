import SwiftUI

/// The djaykit connection at a glance, with the retry when its feed is gone.
@MainActor
struct ServiceView: View {
    @ObservedObject var service: RigService
    @ObservedObject var model: RigModel

    var body: some View {
        let connected = model.panels.readout.isServiceConnected
        StatusTile(
            title: "djaykit",
            status: connected ? "Connected" : "Not connected",
            details: [service.status],
            tone: connected ? .good : .attention
        ) {
            PerformanceServiceRetry(model: model)
        }
    }
}
