import AppKit
import SwiftUI

/// Private operator controls. Host in the DJ Rig sheet only, never on the
/// audience surface.
struct AudienceView: View {
    @ObservedObject var manager: AudienceManager
    @ObservedObject private var output: AudienceOutput
    @State private var showsSchedule = false

    init(manager: AudienceManager) {
        self.manager = manager
        output = manager.output
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            outputControls.padding(16)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    sceneSetup
                    scheduleControls
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { output.refreshDestinations() }
        .onReceive(screenChanges) { _ in
            output.refreshDestinations()
            if !manager.armed, !output.destinations.contains(where: { $0.id == manager.display }) {
                manager.display = nil
            }
        }
    }

    private var outputControls: some View {
        RigSection {
            VStack(alignment: .leading, spacing: 4) {
                RigStatus(
                    manager.outputLabel,
                    color: manager.isPreview ? .orange : (manager.armed ? .green : .secondary)
                )
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("audience.output")
                if manager.armed {
                    Text(sceneDescription)
                        .font(.headline)
                }
                Text(manager.status)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("audience.status")
            }
            HStack(spacing: 8) {
                Button("Blackout", action: manager.cutToBlack)
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .help("Cut to black immediately. Resume scene restores the selected scene.")
                    .accessibilityIdentifier("audience.blackout")
                Button("Safe / Fallback", action: manager.safe)
                    .help("End any rehearsal and select Black.")
                    .accessibilityIdentifier("audience.safe")
                Button("Resume scene", action: manager.resume)
                    .disabled(!manager.cutActive)
                    .accessibilityIdentifier("audience.resume")
                Button("Close / Stop", action: manager.disarm)
                    .disabled(!manager.armed)
                    .help("Close output and revoke track sharing.")
                    .accessibilityIdentifier("audience.stop")
            }
            .fixedSize(horizontal: true, vertical: false)
        }
    }

    private var sceneDescription: String {
        if manager.cutActive {
            return "Blackout active"
        }
        return switch manager.scene {
        case .blackout: "Showing black"
        case .nowPlaying(nil): "Now Playing · artwork only"
        case .nowPlaying(.some): "Now Playing · title and artist"
        case .countdown: "Showing countdown"
        case .celebration: "Showing celebration"
        case .visual: "Showing Visual scene"
        }
    }

    private var sceneSetup: some View {
        RigSection("Destination and scene", systemImage: "display") {
            HStack(spacing: 8) {
                displayPicker
                Button("Arm display", action: manager.armDisplay)
                    .disabled(!manager.canArm || manager.display == nil)
                    .fixedSize()
                    .accessibilityIdentifier("audience.armDisplay")
                Button("Preview window", action: manager.armPreview)
                    .disabled(!manager.canArm)
                    .fixedSize()
                    .help("Open a preview on this Mac only.")
                    .accessibilityIdentifier("audience.preview")
            }
            modePicker
            AudienceVisualPicker(source: $output.visualSource)
                .disabled(!manager.canArm)
            Toggle(
                "Show title and artist to the audience",
                isOn: Binding(get: { manager.shareTrack }, set: manager.setShareTrack)
            )
            .accessibilityIdentifier("audience.shareTrack")

            if manager.locked {
                Label("Performance Lock is on. Unlock to arm output or edit the schedule.", systemImage: "lock")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var screenChanges: NotificationCenter.Publisher {
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
    }

    private var displayPicker: some View {
        Picker("Display", selection: $manager.display) {
            Text("No display selected").tag(UInt32?.none)
            ForEach(output.destinations, id: \.id) { destination in
                Text(destination.name).tag(UInt32?.some(destination.id))
            }
        }
        .disabled(manager.armed)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("audience.display")
    }

    private var modePicker: some View {
        Picker("Scene", selection: Binding(get: { manager.mode }, set: manager.selectMode)) {
            ForEach(AudienceMode.allCases, id: \.self) { mode in
                Text(Self.title(mode)).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("audience.mode")
    }

    private var scheduleControls: some View {
        RigSection("Countdown schedule", systemImage: "clock") {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(manager.rehearsalTarget == nil ? "Target: \(manager.targetDescription)" :
                        "Rehearsal only: \(manager.targetDescription)")
                        .font(.callout.bold())
                    if let remaining = manager.remainingSeconds {
                        Text(manager.armed ? "Wall-clock time left: \(remaining) s" :
                            "Wall-clock time left at last update: \(remaining) s")
                            .font(.callout)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .help("The countdown uses the venue clock, independently of djay.")
                            .accessibilityIdentifier("audience.remaining")
                    }
                }
                Spacer(minLength: 0)
                Button(manager.rehearsalTarget == nil ? "Rehearse 35 min" : "End rehearsal",
                       action: manager.toggleRehearsal)
                    .disabled(manager.rehearsalTarget == nil &&
                        (!manager.armed || manager.cutActive || manager.locked || manager.scheduleError != nil))
                    .fixedSize()
                    .accessibilityIdentifier("audience.rehearsal")
            }
            Button {
                showsSchedule.toggle()
            } label: {
                Label("Schedule settings", systemImage: showsSchedule ? "chevron.down" : "chevron.right")
            }
            .buttonStyle(.borderless)
            .accessibilityValue(showsSchedule ? "Expanded" : "Collapsed")
            .accessibilityIdentifier("audience.schedule")
            if showsSchedule {
                scheduleFields
            }
            if let error = manager.scheduleError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var scheduleFields: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                scheduleField("Venue time zone", text: $manager.timeZoneText, identifier: "audience.timeZone")
                scheduleField("Display latency (ms)", text: $manager.latencyText, identifier: "audience.latency")
            }
            Button("Apply schedule", action: manager.applySchedule)
                .disabled(!manager.scheduleEditable)
                .accessibilityIdentifier("audience.apply")
        }
        .padding(.top, 8)
    }

    private func scheduleField(_ label: String, text: Binding<String>, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.callout)
                .accessibilityHidden(true)
            TextField(label, text: text)
                .labelsHidden()
                .disabled(!manager.scheduleEditable)
                .accessibilityLabel(label)
                .accessibilityIdentifier(identifier)
        }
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
