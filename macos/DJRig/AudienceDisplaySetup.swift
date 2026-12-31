import SwiftUI

/// The operator connects the receiver in macOS. Opening settings never selects or arms a display.
struct AudienceDisplaySetup: View {
    let blocker: String?
    let locked: Bool
    @Environment(\.openURL) private var openURL
    @State private var shortcutFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Connect Apple TV / AirPlay", systemImage: "airplayvideo")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                    .operatorTarget("audience.setup")
                Spacer()
                Button("Open Displays", action: openDisplays)
                    .disabled(locked)
                    .help("Open macOS display settings without connecting or arming a display.")
                    .operatorTarget("audience.displays")
            }
            if shortcutFailed {
                Text("Shortcut unavailable. Open \(settingsPath) manually.")
                    .foregroundStyle(.orange)
                    .operatorTarget("audience.displaysFailed")
            }
            Text("Keep the feed blank. In \(settingsPath), add Apple TV as an extended display, not a mirror. "
                + "Keep this Mac primary and check DJ audio before and after connecting.")
                .foregroundStyle(.secondary)
            Text(blocker ?? "Arm display, then verify black before selecting a scene.")
                .fontWeight(.medium)
                .operatorTarget("audience.nextStep")
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var settingsPath: String {
        if #available(macOS 13, *) {
            return "System Settings → Displays"
        }
        return "System Preferences → Displays"
    }

    private func openDisplays() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.displays") else {
            shortcutFailed = true
            return
        }
        openURL(url) { accepted in shortcutFailed = !accepted }
    }
}
