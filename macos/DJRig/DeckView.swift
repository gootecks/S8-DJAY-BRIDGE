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
            VStack(alignment: .leading, spacing: 16) {
                header
                if let error = model.exampleError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                HStack(alignment: .top, spacing: 12) {
                    deckTile(status: deckStatus, hasLiveData: hasLiveData)
                        .frame(width: 220)
                    ServiceView(service: model.service, model: model)
                        .frame(width: 220)
                    hardwareTile
                }
                .fixedSize(horizontal: false, vertical: true)
                TitleRefreshView(service: model.service, model: model)
                PerformanceControls(
                    model: model, hardware: hardware, preflight: preflight,
                    failure: preflightFailure ?? hardware.failure,
                    requestStart: requestStart, openSetup: openSetup
                )
                Divider()
                if model.showingExample {
                    exampleBanner
                } else {
                    PracticeBar(model: model, workspace: model.workspace, document: $practice)
                }
                HStack(alignment: .top, spacing: 16) {
                    deck(on: .left, title: "Left deck")
                    deck(on: .right, title: "Right deck")
                }
                SessionDetails(store: model.sessionDetails)
            }
            .padding(20)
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
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("DJ Rig")
                .font(.title2.weight(.bold))
            Text("Kontrol S8 · Two-deck monitor")
                .foregroundStyle(.secondary)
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

    private func deckTile(status: String, hasLiveData: Bool) -> some View {
        let connected = model.panels.readout.isServiceConnected
        let waiting = connected && !hasLiveData
        return StatusTile(
            title: "Deck data",
            status: status,
            details: waiting ? ["No fresh deck data. Check djay’s OSC destination: 127.0.0.1:10000."] : [],
            tone: hasLiveData ? .good : waiting ? .attention : .idle
        )
    }

    private var hardwareTile: some View {
        let title = "Kontrol S8"
        let handover = hardware.isIdle ? [] : [
            "Keep Controller Editor closed until NIHardwareAgent is restored. "
                + "If the S8 is dark or unresponsive, stop DJ Rig. Do not change modes."
        ]
        if preflightFailure != nil {
            return StatusTile(
                title: title, status: "Not started", details: ["See the message by Start S8."] + handover,
                tone: .attention
            )
        }
        if hardware.failure != nil {
            return StatusTile(
                title: title, status: "Needs attention", details: ["See the message by Start S8."] + handover,
                tone: .attention
            )
        }
        if hardware.isIdle, !hardware.needsRecovery {
            return StatusTile(
                title: title, status: "Off",
                details: ["With NIHardwareAgent running, confirm the normal S8 labels in Controller Editor, "
                    + "save your changes, and quit Controller Editor before choosing Start S8."],
                tone: .idle
            )
        }
        return StatusTile(
            title: title,
            status: hardware.isRunning ? "Running" : hardware.needsRecovery ? "Needs recovery" : "Working…",
            details: [hardware.status] + handover,
            tone: hardware.isRunning ? .good : hardware.needsRecovery ? .attention : .idle
        )
    }

    private var exampleBanner: some View {
        Label("Offline example · Recorded snapshot for this Mac only.", systemImage: "info.circle")
            .font(.callout.weight(.semibold))
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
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
        VStack(alignment: .leading, spacing: 8) {
            header
            if model.showingExample {
                // The bundled example is a Mac-only snapshot, never routed through the workspace pages.
                DeckPicture(snapshot: model.panels.laptopDeck(on: side))
                    .equatable()
            } else {
                notes(workspace.deck(side.panel))
                PagePicture(input: workspace.input(side.panel, decks: model.panels.readout.decks))
                    .equatable()
                WorkspaceBar(workspace: workspace, side: side.panel)
            }
        }
        .frame(minWidth: 420, maxWidth: .infinity)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(.headline)
            if model.showingExample {
                Spacer()
                if let snapshot = model.panels.laptopDeck(on: side) {
                    Text("Deck \(deckLetter(snapshot.deck)) · Example")
                        .foregroundStyle(.secondary)
                }
            } else {
                source(workspace.deck(side.panel))
                Spacer()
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

    private func source(_ deck: Int) -> some View {
        let readout = model.panels.readout
        let reading = readout.deckReadings[deck]
        let source = readout.source != nil && reading != nil ? "djaykit" : "Unavailable"
        let age = reading?.observationAgeMilliseconds.map {
            "\(($0 / 1000).formatted(.number.precision(.fractionLength(1)))) s"
        } ?? "Unavailable"
        return Text("Source: \(source) · Age: \(age)")
            .font(.caption)
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .lineLimit(1)
    }

    /// Title and metadata caveats for the selected deck; nothing when there are none.
    @ViewBuilder
    private func notes(_ deck: Int) -> some View {
        let readout = model.panels.readout
        let lastTitle = readout.lastKnownTitles[deck]
        let guidance = readout.metadataGuidance(for: deck)
        if lastTitle != nil || guidance != nil {
            VStack(alignment: .leading, spacing: 2) {
                if let lastTitle {
                    Text("Last known title (unverified): \(lastTitle)")
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let guidance {
                    Text(guidance)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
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
