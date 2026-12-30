import SwiftUI

/// Independent of S8 ownership, replay and Performance Lock.
struct ArmedAudienceBar: View {
    @ObservedObject var manager: AudienceManager
    let open: () -> Void

    var body: some View {
        if manager.armed {
            HStack {
                RigStatus(manager.isPreview ? "Mac preview only" : manager.outputLabel, color: .orange)
                    .lineLimit(1)
                    .help(manager.outputLabel)
                if manager.cutActive {
                    Text("Blackout active").font(.callout.bold())
                }
                Spacer(minLength: 4)
                Button("Audience", action: open)
                    .fixedSize()
                Button("Blackout", action: manager.cutToBlack)
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .disabled(manager.cutActive)
                    .fixedSize()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.bar)
        }
    }
}
