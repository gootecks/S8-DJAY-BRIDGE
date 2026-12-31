import SwiftUI

/// Private Now Playing configuration; field selections never grant consent.
struct AudienceLayoutControls: View {
    @ObservedObject var manager: AudienceManager

    var body: some View {
        RigSection("Now Playing layout", systemImage: "rectangle.split.2x2") {
            if manager.locked {
                Label(
                    "Performance Lock is on. Unlock in Devices to edit settings or allow sharing. "
                        + "You can still turn sharing off.",
                    systemImage: "lock"
                )
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            presentationSettings
            Toggle(
                "Show title and artist to the audience",
                isOn: Binding(get: { manager.shareTrack }, set: manager.setShareTrack)
            )
            .disabled(manager.locked && !manager.shareTrack)
            .operatorTarget("audience.shareTrack")
            Text("Title and artist require this permission and a fresh, verified track.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("Embedded artwork may contain lettering even when title and artist sharing is off.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if manager.armed, let fields = AudienceSceneStatus.visibleTrackFields(in: manager.scene) {
                Text("Visible on output: \(fields)")
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var presentationSettings: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Layout", selection: Binding(get: { manager.layout }, set: manager.selectLayout)) {
                ForEach(AudienceLayout.allCases, id: \.self) { layout in
                    Text(layout.label).tag(layout)
                }
            }
            .operatorTarget("audience.layout")
            Text(layoutGuidance)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("Fields to show")
                .font(.callout.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            fields
                .toggleStyle(.checkbox)
            Toggle(
                "Visual backdrop",
                isOn: Binding(get: { manager.visualBackdrop }, set: manager.setVisualBackdrop)
            )
            .operatorTarget("audience.backdrop")
            Text("Keep Visual running behind Now Playing, even when no track can be shown.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .disabled(manager.locked)
    }

    private var fields: some View {
        HStack(spacing: 14) {
            Toggle("Artwork", isOn: Binding(get: { manager.showsArtwork }, set: manager.setArtwork))
                .operatorTarget("audience.artwork")
            Toggle("Title", isOn: Binding(get: { manager.showsTitle }, set: manager.setTitle))
                .operatorTarget("audience.title")
            Toggle("Artist", isOn: Binding(get: { manager.showsArtist }, set: manager.setArtist))
                .operatorTarget("audience.artist")
        }
    }

    private var layoutGuidance: String {
        switch manager.layout {
        case .fixed:
            "Keep each deck in its original grid position."
        case .dominant:
            "Center the deck with the strongest mix level."
        case .split:
            "Keep the left and right decks in equal columns, with space below for the other decks."
        case .follow:
            "Move and resize each deck with its channel fader. Crossfader changes affect opacity, not placement."
        }
    }
}
