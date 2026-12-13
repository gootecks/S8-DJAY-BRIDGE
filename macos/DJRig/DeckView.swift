import S8Views
import SwiftUI

@MainActor
struct DeckView: View {
    @ObservedObject var model: RigModel
    @ObservedObject var hardware: RigHardware
    @State private var confirmsStart = false
    @State private var preflightFailure: String?

    var body: some View {
        let readout = model.panels.readout
        let connected = readout.isServiceConnected
        let hasLiveData = readout.hasLiveDeckData
        let deckStatus = readout.health == "Live" && !hasLiveData ? "Waiting for deck state" : readout.health
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                if let error = model.exampleError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                healthRow(deckStatus: deckStatus, hasLiveData: hasLiveData)
                ServiceView(service: model.service, connected: connected, hasLiveData: hasLiveData)
                if model.showingExample {
                    exampleBanner
                }
                HStack(alignment: .top, spacing: 16) {
                    deck(on: .left, title: "Left deck")
                    deck(on: .right, title: "Right deck")
                }
                Divider()
                hardwareControls
                SessionDetails(store: model.sessionDetails)
            }
            .padding(24)
            .frame(maxWidth: 1180)
            .frame(maxWidth: .infinity)
        }
        .disabled(model.phase == .quitting)
        .alert("Start Kontrol S8?", isPresented: $confirmsStart) {
            Button("Cancel", role: .cancel) {}
            Button("Start S8", role: .destructive) { model.startConfirmed() }
        } message: {
            Text("DJ Rig will stop Native Instruments’ NIHardwareAgent, take control of the Kontrol S8, "
                + "and send LED and panel output. Stop the V1 bridge and any other S8 controller app first.")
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
                Button("Show example", action: model.showExample)
                    .help("Open a bundled example on this Mac without an S8 or djaykit")
            }
        }
    }

    private func healthRow(deckStatus: String, hasLiveData: Bool) -> some View {
        HStack(alignment: .top, spacing: 16) {
            RigHealth(title: "Deck data", status: deckStatus, active: hasLiveData)
            RigHealth(
                title: "Kontrol S8",
                status: hardwareStatus,
                active: hardware.isRunning
            )
        }
    }

    private var hardwareStatus: String {
        if hardware.failure != nil {
            return "See the message by Start S8."
        }
        if hardware.isIdle, !hardware.needsRecovery {
            return "Panels off. Open Controller Editor, then choose Start S8."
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
        let snapshot = model.panels.laptopDeck(on: side)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                if model.showingExample {
                    if let snapshot {
                        Text("Deck \(deckLetter(snapshot.deck)) · Example")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    picker(on: side, title: title)
                }
            }
            if !model.showingExample {
                deckReading(model.panels.selection[side])
            }
            DeckPicture(snapshot: snapshot)
                .equatable()
        }
        .frame(maxWidth: .infinity)
    }

    private func deckReading(_ deck: Int) -> some View {
        let readout = model.panels.readout
        let reading = readout.deckReadings[deck]
        let source = readout.source != nil && reading != nil ? "djaykit" : "Unavailable"
        let age = reading?.observationAgeMilliseconds.map {
            "\(($0 / 1000).formatted(.number.precision(.fractionLength(1)))) s"
        } ?? "Unavailable"
        return VStack(alignment: .leading, spacing: 2) {
            Text("Source: \(source) · Age: \(age)")
                .monospacedDigit()
            if let guidance = readout.metadataGuidance(for: deck) {
                Text(guidance)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func picker(on side: RigSelection.Side, title: String) -> some View {
        let selection = Binding(
            get: { model.panels.selection[side] },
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
    }

    private var hardwareControls: some View {
        let layout = Binding(
            get: { model.layout },
            set: { model.chooseLayout($0) }
        )
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("S8 layout", selection: layout) {
                    ForEach(RigLayout.allCases, id: \.self) { layout in
                        Text(layout.name).tag(layout)
                    }
                }
                .fixedSize()
                .disabled(!model.canChangeLayout)
                Spacer()
                if model.canRetryRecovery {
                    Button("Retry recovery", action: model.retryRecovery)
                }
                Button("Stop", action: model.stop)
                    .disabled(!model.canStop)
                Button("Start S8", action: requestStart)
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canStart)
            }
            if let failure = preflightFailure ?? hardware.failure {
                Label(failure, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func requestStart() {
        do {
            try hardware.checkBeforeStart()
            preflightFailure = nil
            confirmsStart = true
        } catch {
            preflightFailure = error.localizedDescription
        }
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
