import SwiftUI

/// The operator connects the receiver in macOS. Opening settings never selects or arms a display.
struct AudienceDisplaySetup: View {
    let issue: AudienceRejection?
    let selected: AudienceDestination?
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
            Text(nextStep)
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

    private var nextStep: String {
        if locked {
            return "Performance Lock is on. Click Locked, then confirm unlocking in Devices to set up output."
        }
        if let selected {
            return "For \(selected.name), click Safe / Fallback, then Arm display. Verify black on the TV."
        }
        switch issue {
        case .ambiguous:
            return "Display layout unclear. Set one main display in Displays, then reconnect the TV."
        case .mirrored:
            return "Mirroring is on. In Displays, switch the TV to Extended Display before selecting it here."
        case .asleep:
            return "A display is asleep. Wake the TV, then choose it under Display."
        case .missing:
            return "No external display available. Connect in macOS first, then choose the TV under Display."
        case .primary:
            return "The main display cannot be armed. Make this Mac the main display, then select the TV."
        case nil:
            return "Choose the TV under Display. Preview on Mac opens a local window only."
        }
    }

    private func openDisplays() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.displays") else {
            shortcutFailed = true
            return
        }
        openURL(url) { accepted in shortcutFailed = !accepted }
    }
}
