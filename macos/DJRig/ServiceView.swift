import SwiftUI

@MainActor
struct ServiceView: View {
    @ObservedObject var service: RigService
    @ObservedObject var model: RigModel
    @State private var confirming = false
    @State private var recovering = false

    var body: some View {
        let readout = model.panels.readout
        let connected = readout.isServiceConnected
        let waiting = connected && !readout.hasLiveDeckData
        VStack(alignment: .leading, spacing: 4) {
            Text("djaykit service").font(.subheadline.weight(.semibold))
            Text(connected ? "Connection: Connected" : "Connection: Not connected")
                .font(.callout.weight(.semibold))
            Text(service.status).font(.callout).foregroundStyle(.secondary)
            Toggle(
                "Automatically refresh missing titles at startup",
                isOn: Binding(
                    get: { model.automaticTitleRefreshEnabled },
                    set: { model.setAutomaticTitleRefresh($0) }
                )
            )
            .disabled(model.isLocked && !model.automaticTitleRefreshEnabled)
            Text("Off by default. When it can verify all four decks are stopped and the S8 is off, "
                + "DJ Rig can briefly interrupt its local OSC feed once at startup.")
                .font(.caption).foregroundStyle(.secondary)
            if waiting {
                Text("No fresh deck data. Check djay’s OSC destination: 127.0.0.1:10000.")
                    .font(.callout)
            }
            if readout.needsSenderRefresh || model.titleRefresh != nil {
                Button(model.titleRefresh == nil ? "Refresh titles…" : "Refreshing titles…") {
                    confirming = true
                }
                .disabled(!model.canRefreshTitles)
                .alert("Are all four decks stopped?", isPresented: $confirming) {
                    Button("Cancel", role: .cancel) {}
                    Button("All stopped — refresh", role: .destructive) {
                        recovering = true
                        model.refreshTitlesConfirmed()
                    }
                    .disabled(!model.canRefreshTitles)
                } message: {
                    Text("Check A, B, C and D in djay, including hidden decks. Only proceed outside a set. "
                        + "DJ Rig will restart djay’s OSC sender, briefly interrupting data for all decks.")
                }
                if readout.playbackDetected {
                    Text("Playback detected. Wait until the set is over.").font(.callout)
                } else if !service.isUsingBundled, model.titleRefresh == nil {
                    Text("DJ Rig won’t interrupt another receiver. See the manual instructions below.").font(.callout)
                } else if model.titleRefresh == nil, let refusal = model.manualTitleRefreshRefusal {
                    if refusal != model.refreshFailure {
                        Text(refusal).font(.callout)
                    }
                }
            }
            if let failure = model.refreshFailure {
                Text(failure).font(.callout).foregroundStyle(.orange)
            }
            if recovering || readout.needsSenderRefresh {
                DisclosureGroup("Recover track titles", isExpanded: $recovering) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(readout.recoveryInstructions)
                            .fixedSize(horizontal: false, vertical: true)
                        ForEach(1 ... 4, id: \.self) { deck in
                            Text("Deck \(deckLetter(deck)): \(readout.recoveryStatus(for: deck))")
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .font(.callout)
                    .textSelection(.enabled)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
    }
}
