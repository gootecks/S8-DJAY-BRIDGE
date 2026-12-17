import S8Views
import SwiftUI

@MainActor
struct DeckView: View {
    @ObservedObject var model: RigModel
    @ObservedObject var hardware: RigHardware
    @ObservedObject var preflight: RigPreflightMonitor
    @State private var practice: PracticeDocument?
    @State private var confirmsStart = false
    @State private var preflightFailure: String?
    @State private var showsSetup = false
    @State private var setupTab = PerformanceTab.devices

    var body: some View {
        if let replay = model.replay {
            PracticeReplayView(replay: replay, back: model.endReplay)
        } else {
            live
        }
    }

    private var live: some View {
        let readout = model.panels.readout
        let hasLiveData = readout.hasLiveDeckData
        let deckStatus = readout.health == "Live" && !hasLiveData ? "Waiting for deck state" : readout.health
        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if let error = model.exampleError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                healthRow(deckStatus: deckStatus, hasLiveData: hasLiveData)
                ServiceView(service: model.service, model: model)
                PerformanceServiceRetry(model: model)
                if model.showingExample {
                    exampleBanner
                } else {
                    PracticeBar(model: model, workspace: model.workspace, document: $practice)
                }
                HStack(alignment: .top, spacing: 16) {
                    deck(on: .left, title: "Left deck")
                    deck(on: .right, title: "Right deck")
                }
                Divider()
                PerformanceControls(
                    model: model, hardware: hardware, preflight: preflight,
                    failure: preflightFailure ?? hardware.failure,
                    requestStart: requestStart, openSetup: openSetup
                )
                if !hardware.isIdle {
                    Text("Keep Controller Editor closed until NIHardwareAgent is restored. "
                        + "If the S8 is dark or unresponsive, stop DJ Rig. Do not change modes.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                SessionDetails(store: model.sessionDetails)
            }
            .padding(24)
            .frame(maxWidth: 1180)
            .frame(maxWidth: .infinity)
        }
        .disabled(model.phase == .quitting)
        .sheet(isPresented: $showsSetup) {
            PerformanceSetup(model: model, preflight: preflight, tab: $setupTab) { showsSetup = false }
        }
        .alert("Start Kontrol S8?", isPresented: $confirmsStart) {
            Button("Cancel", role: .cancel) {}
            Button("Start S8", role: .destructive) { model.startConfirmed() }
        } message: {
            Text("Start only after confirming the normal S8 labels in Controller Editor with NIHardwareAgent running, "
                + "saving your changes, and quitting Controller Editor normally. DJ Rig will stop NIHardwareAgent "
                + "and take control of the S8. Keep Controller Editor closed until DJ Rig has stopped and restored "
                + "NIHardwareAgent. If the S8 is dark or unresponsive, stop DJ Rig; do not change modes.\n\n"
                + "\(model.workspace.browseRoute.summary). Pressing a knob routed to djay can load a track.")
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("DJ Rig")
                    .font(.largeTitle.weight(.bold))
                Text("Kontrol S8 · Two-deck monitor")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if model.showingExample {
                Button("Back to live", action: model.showLive)
            } else {
                Button("Show example") { model.showExample() }
                    .disabled(model.isLocked)
                    .help(model.lockedGuidance ?? "Open a bundled example on this Mac without an S8 or djaykit")
            }
        }
    }

    private func healthRow(deckStatus: String, hasLiveData: Bool) -> some View {
        HStack(alignment: .top, spacing: 16) {
            RigHealth(title: "Deck data", status: deckStatus, active: hasLiveData)
            RigHealth(
                title: "Kontrol S8 bridge",
                status: hardwareStatus,
                active: hardware.isRunning
            )
        }
    }

    private var hardwareStatus: String {
        if preflightFailure != nil {
            return "Not started. See the message by Start S8."
        }
        if hardware.failure != nil {
            return "See the message by Start S8."
        }
        if hardware.isIdle, !hardware.needsRecovery {
            return "With NIHardwareAgent running, confirm the normal S8 labels in Controller Editor, "
                + "save your changes, and quit Controller Editor before choosing Start S8."
        }
        return hardware.status
    }

    private var exampleBanner: some View {
        Label("Offline example · Recorded snapshot for this Mac only.", systemImage: "info.circle")
            .font(.callout.weight(.semibold))
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }

    private func deck(on side: RigSelection.Side, title: String) -> some View {
        WorkspaceDeck(model: model, workspace: model.workspace, side: side, title: title)
    }

    private func openSetup(_ tab: PerformanceTab) {
        setupTab = tab
        showsSetup = true
    }

    private func requestStart() {
        guard model.canStart else { return }
        do {
            try hardware.checkBeforeStart()
            preflightFailure = nil
            confirmsStart = true
        } catch {
            preflightFailure = "Start S8 did not start the bridge. \(error.localizedDescription)"
        }
    }
}

/// One side: header, reading, the panel preview the bridge would draw, and its workspace controls.
@MainActor
private struct WorkspaceDeck: View {
    @ObservedObject var model: RigModel
    @ObservedObject var workspace: RigWorkspace
    let side: RigSelection.Side
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if model.showingExample {
                // The bundled example is a Mac-only snapshot, never routed through the workspace pages.
                DeckPicture(snapshot: model.panels.laptopDeck(on: side))
                    .equatable()
            } else {
                reading(workspace.deck(side.panel))
                PagePicture(input: workspace.input(side.panel, decks: model.panels.readout.decks))
                    .equatable()
                WorkspaceBar(workspace: workspace, side: side.panel)
            }
        }
        .frame(minWidth: 420, maxWidth: .infinity)
    }

    private var header: some View {
        HStack {
            Text(title).font(.headline)
            Spacer()
            if model.showingExample {
                if let snapshot = model.panels.laptopDeck(on: side) {
                    Text("Deck \(deckLetter(snapshot.deck)) · Example")
                        .foregroundStyle(.secondary)
                }
            } else {
                picker
            }
        }
    }

    private var picker: some View {
        let selection = Binding(
            get: { workspace.deck(side.panel) },
            set: { model.select($0, on: side) }
        )
        return Picker(title, selection: selection) {
            ForEach(side.decks, id: \.self) { deck in
                Text(deckLetter(deck)).tag(deck)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 94)
        .accessibilityLabel("\(title) deck")
    }

    private func reading(_ deck: Int) -> some View {
        let readout = model.panels.readout
        let reading = readout.deckReadings[deck]
        let source = readout.source != nil && reading != nil ? "djaykit" : "Unavailable"
        let age = reading?.observationAgeMilliseconds.map {
            "\(($0 / 1000).formatted(.number.precision(.fractionLength(1)))) s"
        } ?? "Unavailable"
        return VStack(alignment: .leading, spacing: 2) {
            Text("Source: \(source) · Age: \(age)")
                .monospacedDigit()
            if let title = readout.lastPausedTitles[deck] {
                Text("Last known title (unverified): \(title)")
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let guidance = readout.metadataGuidance(for: deck) {
                Text(guidance)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

/// The panel image the bridge would draw, rendered from the same input.
struct PagePicture: View, Equatable {
    let input: RigPageInput

    var body: some View {
        let image = RigPageRenderer.render(input).cgImage
        Color.black
            .aspectRatio(480.0 / 272.0, contentMode: .fit)
            .overlay {
                if let image {
                    Image(image, scale: 1, label: Text(description))
                        .resizable()
                        .interpolation(.high)
                } else {
                    Text("Panel image unavailable")
                        .font(.callout)
                        .foregroundStyle(.white)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var description: String {
        let deck = input.deck
        let track = [deck.title, deck.artist].compactMap { $0 }.joined(separator: " – ")
        let detail = track.isEmpty ? deck.notice ?? "No track" : track
        let mode = input.replaySpeed.map { "REPLAY \($0)×" } ?? input.page.title
        let card = input.practice.map { " · \($0.title): \($0.lines.joined(separator: ", "))" } ?? ""
        return "\(mode) page, deck \(deckLetter(deck.deck)), \(detail)\(card)"
    }
}

private struct RigHealth: View {
    let title: String
    let status: String
    let active: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: active ? "checkmark.circle.fill" : "circle.dotted")
                .foregroundStyle(active ? Color.green : Color.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(status).font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
    }
}

private struct DeckPicture: View, Equatable {
    let snapshot: DeckSnapshot?

    var body: some View {
        let image = snapshot.map(DeckPanelRenderer.render)?.cgImage
        Color.black
            .aspectRatio(480.0 / 272.0, contentMode: .fit)
            .overlay {
                if let image {
                    Image(image, scale: 1, label: Text(description))
                        .resizable()
                        .interpolation(.high)
                } else {
                    Text(snapshot == nil ? "No example on this side" : "Panel image unavailable")
                        .font(.callout)
                        .foregroundStyle(.white)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var description: String {
        guard let snapshot else { return "No example on this side" }
        let track = [snapshot.title, snapshot.artist].compactMap { $0 }.joined(separator: " – ")
        let playback = snapshot.playing ? "Playing" : "Paused"
        let transport = snapshot.playbackInferred ? "\(playback) (estimated)" : playback
        let detail = track.isEmpty ? snapshot.notice ?? "No track" : "\(track), \(transport)"
        return "Deck \(deckLetter(snapshot.deck)), \(detail)"
    }
}

func deckLetter(_ deck: Int) -> String {
    switch deck {
    case 1: "A"
    case 2: "B"
    case 3: "C"
    case 4: "D"
    default: "\(deck)"
    }
}
