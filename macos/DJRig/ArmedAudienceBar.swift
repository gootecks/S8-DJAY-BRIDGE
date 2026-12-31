import SwiftUI

/// Independent of S8 ownership, replay and Performance Lock.
struct ArmedAudienceBar: View {
    @ObservedObject var manager: AudienceManager
    let open: () -> Void

    var body: some View {
        if manager.armed {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    RigStatus(manager.isPreview ? "Mac preview only" : manager.outputLabel, color: .orange)
                        .lineLimit(1)
                        .help(manager.outputLabel)
                    Text(AudienceSceneStatus.label(for: manager))
                        .font(manager.cutActive ? .callout.bold() : .callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 4)
                Button("Audience", action: open)
                    .help("Open the audience layer and output controls.")
                    .fixedSize()
                if manager.cutActive {
                    Button("Resume output", action: manager.resume)
                        .help("Show enabled layers that are ready, without restoring sharing or restarting audio.")
                        .fixedSize()
                        .operatorTarget("audience.bar.resume")
                }
                Button("Blackout", action: manager.cutToBlack)
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .help("Hide every layer and stop AirPlay master audio.")
                    .disabled(manager.cutActive)
                    .fixedSize()
                    .operatorTarget("audience.bar.blackout")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.bar)
        }
    }
}
