import SwiftUI

/// Missing-title recovery: the startup preference, the manual refresh and the step-by-step recovery.
@MainActor
struct TitleRefreshView: View {
    @ObservedObject var service: RigService
    @ObservedObject var model: RigModel
    @State private var confirming = false
    @State private var recovering = false

    var body: some View {
        let readout = model.panels.readout
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("Track titles")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Toggle(
                    "Automatically refresh missing titles at startup",
                    isOn: Binding(
                        get: { model.automaticTitleRefreshEnabled },
                        set: { model.setAutomaticTitleRefresh($0) }
                    )
                )
                .disabled(model.isLocked && !model.automaticTitleRefreshEnabled)
                Spacer(minLength: 0)
                if readout.needsSenderRefresh || model.titleRefresh != nil {
                    refreshButton
                }
            }
            Text("Off by default. When it can verify all four decks are stopped and the S8 is off, "
                + "DJ Rig can briefly interrupt its local OSC feed once at startup.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if readout.needsSenderRefresh || model.titleRefresh != nil {
                refusal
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
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
    }

    private var refreshButton: some View {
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
    }

    /// Why a manual refresh is unavailable right now, unless the failure below already says so.
    @ViewBuilder
    private var refusal: some View {
        if model.panels.readout.playbackDetected {
            Text("Playback detected. Wait until the set is over.").font(.callout)
        } else if !service.isUsingBundled, model.titleRefresh == nil {
            Text("DJ Rig won’t interrupt another receiver. See the manual instructions below.").font(.callout)
        } else if let refusal = manualRefusal {
            Text(refusal).font(.callout)
        }
    }

    private var manualRefusal: String? {
        guard model.titleRefresh == nil, let refusal = model.manualTitleRefreshRefusal else { return nil }
        return refusal == model.refreshFailure ? nil : refusal
    }
}
