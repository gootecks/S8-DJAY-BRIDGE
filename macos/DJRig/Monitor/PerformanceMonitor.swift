import SwiftUI

@MainActor
struct PerformanceMonitor: View {
    @ObservedObject var model: RigModel

    var body: some View {
        HStack(spacing: 0) {
            MonitorChannel(model: model, workspace: model.workspace, side: .left)
            Divider().padding(.vertical, 20)
            MonitorChannel(model: model, workspace: model.workspace, side: .right)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
