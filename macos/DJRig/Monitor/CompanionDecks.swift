import SwiftUI

@MainActor
struct CompanionDecks: View {
    @ObservedObject private var model: RigModel
    @ObservedObject private var workspace: RigWorkspace

    init(model: RigModel) {
        self.model = model
        workspace = model.workspace
    }

    var body: some View {
        VStack(spacing: 0) {
            CompanionDeckRow(deck: MonitorDeck(model: model, workspace: workspace, side: .left))
            Divider().padding(.horizontal, 20)
            CompanionDeckRow(deck: MonitorDeck(model: model, workspace: workspace, side: .right))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
