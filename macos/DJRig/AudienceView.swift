import AppKit
import SwiftUI

/// Private operator workspace. Never host on the audience surface.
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
            outputControls
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    sceneSetup
                    audioRoutes
                    AudienceRelaySetup(manager: manager, relay: manager.relay)
                    scheduleControls
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            refreshDisplays()
            manager.refreshAudioRoutes()
        }
        .onReceive(screenChanges) { _ in refreshDisplays() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            manager.refreshAudioRoutes()
        }
    }

    private var selected: AudienceDestination? {
        output.destinations.first { $0.id == manager.display }
    }

    private func refreshDisplays() {
        output.refreshDestinations()
        manager.checkRelayDisplay()
        if !manager.armed, manager.display != nil, selected == nil {
            manager.display = nil
        }
    }

    private var outputControls: some View {
        RigSection {
            safetyActions
            outputStatus
            AudienceRelayStatus(relay: manager.relay)
        }
    }

    private var outputStatus: some View {
        VStack(alignment: .leading, spacing: 4) {
            RigStatus(
                manager.outputLabel,
                color: manager.isPreview ? .orange : (manager.armed ? .green : .secondary)
            )
            .accessibilityIdentifier("audience.output")
            if manager.armed {
                Text(sceneDescription)
                    .font(.headline)
            }
            Text(manager.status)
                .font(.callout)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("audience.status")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var safetyActions: some View {
        HStack(spacing: 8) {
            Button("Blackout", action: manager.cutToBlack)
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .help("Cut to black and stop AirPlay master audio. Resume scene restores only the picture.")
                .operatorTarget("audience.blackout")
            Button("Safe / Fallback", action: manager.safe)
                .help("End any rehearsal, stop AirPlay master audio and select Black.")
                .operatorTarget("audience.safe")
            Button("Resume scene", action: manager.resume)
                .disabled(!manager.cutActive)
                .operatorTarget("audience.resume")
            Button("Close / Stop", action: manager.disarm)
                .disabled(!manager.armed)
                .help("Close output and revoke track sharing.")
                .operatorTarget("audience.stop")
        }
        .fixedSize()
    }
}

extension AudienceView {
    private var sceneDescription: String {
        if manager.cutActive {
            return "Blackout active"
        }
        return switch manager.scene {
        case .blackout: "Showing black"
        case let .nowPlaying(track): nowPlayingDescription(track)
        case .countdown: "Showing countdown"
        case .celebration: "Showing celebration"
        case .visual: "Showing Visual scene"
        }
    }

    private func nowPlayingDescription(_ track: PublicTrack?) -> String {
        let layers = track?.visibleLayers ?? []
        if layers.count > 1 {
            let hasText = layers.contains { AudienceArtCopy.fields($0) != nil }
            let content = hasText ? "artwork and shared text" : "artwork only"
            return "Now Playing · \(layers.count) decks · \(content)"
        }
        let layer = layers.first
        let artwork = layer?.artwork == nil ? "generated artwork" : "embedded artwork"
        guard let fields = AudienceArtCopy.fields(layer) else {
            return "Now Playing · \(artwork) only"
        }
        let text = if fields.artist.isEmpty {
            "title"
        } else if fields.title.isEmpty {
            "artist"
        } else {
            "title and artist"
        }
        return "Now Playing · \(text) with \(artwork)"
    }

    private var sceneSetup: some View {
        RigSection {
            if !manager.armed {
                AudienceDisplaySetup(
                    issue: output.setupIssue, selected: selected, locked: manager.locked
                )
            }
            HStack(spacing: 8) {
                displayPicker
                armActions
            }
            modePicker
            AudienceVisualPicker(source: $output.visualSource)
                .disabled(!manager.canArm)
            Toggle(
                "Show title and artist to the audience",
                isOn: Binding(get: { manager.shareTrack }, set: manager.setShareTrack)
            )
            .operatorTarget("audience.shareTrack")
            Text("Embedded artwork may contain lettering even when title and artist sharing is off.")
                .font(.callout)
                .foregroundStyle(.secondary)

            if manager.armed, manager.locked {
                Label("Performance Lock is on. Unlock in Devices to edit the schedule.", systemImage: "lock")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var armActions: some View {
        HStack(spacing: 8) {
            Button("Arm display", action: manager.armDisplay)
                .disabled(!manager.canArm || selected == nil)
                .operatorTarget("audience.armDisplay")
            Button("Preview on Mac", action: manager.armPreview)
                .disabled(!manager.canArm)
                .help("Open a preview on this Mac only.")
                .operatorTarget("audience.preview")
        }
        .fixedSize()
    }

    private var screenChanges: NotificationCenter.Publisher {
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
    }

    private var displayPicker: some View {
        Picker("Display", selection: $manager.display) {
            Text(output.destinations.isEmpty ? "No extended display available" : "Choose a display")
                .tag(UInt32?.none)
            ForEach(output.destinations, id: \.id) { destination in
                Text(destination.name).tag(UInt32?.some(destination.id))
            }
        }
        .disabled(!manager.canArm || output.destinations.isEmpty)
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

    private var schedulePending: Bool {
        manager.timeZoneText != manager.schedule.timeZoneID ||
            manager.latencyText != String(manager.schedule.latencyMilliseconds)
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
                    .operatorTarget("audience.rehearsal")
            }
            Button {
                showsSchedule.toggle()
            } label: {
                Label("Schedule settings", systemImage: showsSchedule ? "chevron.down" : "chevron.right")
            }
            .buttonStyle(.borderless)
            .accessibilityValue(showsSchedule ? "Expanded" : "Collapsed")
            .operatorTarget("audience.schedule")
            if schedulePending {
                Label("Schedule changes not applied", systemImage: "pencil.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .operatorTarget("audience.schedulePending")
            }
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
                scheduleField("Venue time zone", text: $manager.timeZoneText, identifier: "timeZone")
                scheduleField("Display latency (ms)", text: $manager.latencyText, identifier: "latency")
            }
            Button("Apply schedule", action: manager.applySchedule)
                .disabled(!manager.scheduleEditable)
                .operatorTarget("audience.apply")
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
                .operatorTarget("audience.\(identifier)")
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

private extension AudienceView {
    var audioRoutes: some View {
        RigSection("Audio routes", systemImage: "speaker.wave.2") {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("macOS default output: \(manager.systemAudioDevice?.name ?? "Unknown")")
                    if let device = manager.systemAudioDevice {
                        Text(device.isAirPlay ? "AirPlay output" : "Not AirPlay")
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("audience.systemAudio")
                Spacer(minLength: 8)
                Button("Refresh audio", action: manager.refreshAudioRoutes)
                    .fixedSize()
                    .operatorTarget("audience.refreshAudio")
            }
            if manager.systemAudioChanged {
                Label(
                    "macOS audio output changed or was lost. Check audio before continuing.",
                    systemImage: "exclamationmark.triangle"
                )
                .foregroundStyle(.orange)
                .accessibilityIdentifier("audience.audioChanged")
            }
            Text("djay saved Main: \(manager.savedDjayAudio?.main ?? "Unknown")")
                .accessibilityIdentifier("audience.djayMain")
            Text("djay saved Cue: \(manager.savedDjayAudio?.cue ?? "Unknown")")
                .accessibilityIdentifier("audience.djayCue")
            Text("Saved settings only, not live routing. Verify Main and Cue in djay before opening the feed.")
                .foregroundStyle(.secondary)
        }
        .font(.callout)
    }
}
