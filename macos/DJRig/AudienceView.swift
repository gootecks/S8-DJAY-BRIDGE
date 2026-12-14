import SwiftUI

/// One operator button: label, accessibility id, disabled state and action.
private struct AudienceButtonSpec {
    let title: String
    let identifier: String
    let disabled: Bool
    let action: () -> Void
}

/// Private operator controls. Host in the DJ Rig sheet only, never on the
/// audience surface. Fixed layout: 460 x 590 points, 20 point padding, 10 point
/// spacing, content x20-440. Button rows are two 205 x 30 columns at x 20 and
/// x 235: row 1 y248, row 2 y288, row 3 y328.
struct AudienceView: View {
    static let size = CGSize(width: 460, height: 590)

    @ObservedObject var manager: AudienceManager
    @ObservedObject private var output: AudienceOutput

    init(manager: AudienceManager) {
        self.manager = manager
        output = manager.output
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Audience output (private)")
                .font(.headline)
                .frame(width: 420, height: 24, alignment: .leading)
            Text(manager.outputLabel)
                .font(.callout.weight(.semibold))
                .foregroundColor(manager.isPreview ? .orange : (manager.armed ? .green : .secondary))
                .frame(width: 420, height: 36, alignment: .topLeading)
                .accessibilityIdentifier("audience.output")
            Text(manager.status)
                .font(.callout)
                .frame(width: 420, height: 36, alignment: .topLeading)
                .accessibilityIdentifier("audience.status")
            displayPicker
            modePicker
            shareToggle
            buttonRow(
                AudienceButtonSpec(
                    title: "Arm display", identifier: "audience.armDisplay",
                    disabled: !manager.canArm || manager.display == nil, action: manager.armDisplay
                ),
                AudienceButtonSpec(
                    title: "Preview window", identifier: "audience.preview",
                    disabled: !manager.canArm, action: manager.armPreview
                )
            )
            buttonRow(
                AudienceButtonSpec(
                    title: "Blackout", identifier: "audience.blackout", disabled: false, action: manager.cutToBlack
                ),
                AudienceButtonSpec(
                    title: "Safe / Fallback", identifier: "audience.safe", disabled: false, action: manager.safe
                )
            )
            buttonRow(
                AudienceButtonSpec(
                    title: "Close / Stop", identifier: "audience.stop",
                    disabled: !manager.armed, action: manager.disarm
                ),
                AudienceButtonSpec(
                    title: "Resume scene", identifier: "audience.resume",
                    disabled: !manager.cutActive, action: manager.resume
                )
            )
            scheduleFields
        }
        .onAppear { output.refreshDestinations() }
        .onReceive(screenChanges) { _ in
            output.refreshDestinations()
            if !manager.armed, !output.destinations.contains(where: { $0.id == manager.display }) {
                manager.display = nil
            }
        }
        .padding(20)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
    }

    private var screenChanges: NotificationCenter.Publisher {
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
    }

    private var displayPicker: some View {
        Picker("Display", selection: $manager.display) {
            Text("No display chosen (preview only)").tag(UInt32?.none)
            ForEach(output.destinations, id: \.id) { destination in
                Text(destination.name).tag(UInt32?.some(destination.id))
            }
        }
        .disabled(manager.armed)
        .frame(width: 420, height: 24)
        .accessibilityIdentifier("audience.display")
    }

    private var modePicker: some View {
        Picker("Mode", selection: Binding(get: { manager.mode }, set: manager.selectMode)) {
            ForEach(AudienceMode.allCases, id: \.self) { mode in
                Text(Self.title(mode)).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .frame(width: 420, height: 24)
        .accessibilityIdentifier("audience.mode")
    }

    private var shareToggle: some View {
        Toggle(
            "Show title and artist to the audience",
            isOn: Binding(get: { manager.shareTrack }, set: manager.setShareTrack)
        )
        .frame(width: 420, height: 24, alignment: .leading)
        .accessibilityIdentifier("audience.shareTrack")
    }

    private var scheduleFields: some View {
        VStack(alignment: .leading, spacing: 10) {
            labelledField("Venue time zone", text: $manager.timeZoneText, identifier: "audience.timeZone")
            labelledField("Display latency (ms)", text: $manager.latencyText, identifier: "audience.latency")
            HStack(spacing: 10) {
                Button("Apply schedule", action: manager.applySchedule)
                    .disabled(!manager.scheduleEditable)
                    .frame(width: 205, height: 30)
                    .accessibilityIdentifier("audience.apply")
                Button(manager.rehearsalTarget == nil ? "Rehearse 35 min" : "End rehearsal",
                       action: manager.toggleRehearsal)
                    .disabled(manager.rehearsalTarget == nil &&
                        (!manager.armed || manager.cutActive || manager.locked || manager.scheduleError != nil))
                    .frame(width: 205, height: 30)
                    .accessibilityIdentifier("audience.rehearsal")
            }
            Text(manager.scheduleError ?? " ")
                .font(.caption)
                .foregroundColor(.red)
                .frame(width: 420, height: 30, alignment: .topLeading)
            Text(manager.rehearsalTarget == nil ? "Target: \(manager.targetDescription)" :
                "REHEARSAL ONLY: \(manager.targetDescription)")
                .font(.caption)
                .frame(width: 420, height: 20, alignment: .leading)
            Text(remainingText)
                .font(.caption)
                .frame(width: 420, height: 20, alignment: .leading)
                .accessibilityIdentifier("audience.remaining")
        }
    }

    private var remainingText: String {
        manager.remainingSeconds.map { "Wall-clock time left: \($0) s (independent of djay)" } ?? " "
    }

    private func labelledField(_ label: String, text: Binding<String>, identifier: String) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .frame(width: 150, height: 24, alignment: .leading)
            TextField("", text: text)
                .disabled(!manager.scheduleEditable)
                .frame(width: 260, height: 24)
                .accessibilityIdentifier(identifier)
        }
    }

    private func buttonRow(_ left: AudienceButtonSpec, _ right: AudienceButtonSpec) -> some View {
        HStack(spacing: 10) {
            rowButton(left)
            rowButton(right)
        }
    }

    private func rowButton(_ spec: AudienceButtonSpec) -> some View {
        Button(spec.title, action: spec.action)
            .disabled(spec.disabled)
            .frame(width: 205, height: 30)
            .accessibilityIdentifier(spec.identifier)
    }

    private static func title(_ mode: AudienceMode) -> String {
        switch mode {
        case .blackout: "Black"
        case .nowPlaying: "Now Playing"
        case .countdown: "Countdown"
        case .visual: "Visual"
        }
    }
}
