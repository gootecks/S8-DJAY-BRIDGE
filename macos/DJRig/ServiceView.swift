import SwiftUI

@MainActor
struct ServiceView: View {
    @ObservedObject var service: RigService
    @ObservedObject var model: RigModel
    var compact = false
    @State private var confirming = false
    @State private var recovering = false

    var body: some View {
        let readout = model.panels.readout
        VStack(alignment: .leading, spacing: 12) {
            RigSection("djaykit service", systemImage: "dot.radiowaves.left.and.right") {
                serviceState(readout)
                if compact {
                    recovery(readout)
                    startupSettings
                }
            }
            if !compact {
                RigSection("Deck titles") {
                    deckTitles(readout)
                    recovery(readout)
                }
                RigSection {
                    startupSettings
                }
            }
        }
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

    private func serviceState(_ readout: RigReadout) -> some View {
        let connected = readout.isServiceConnected
        let canRequestRefresh = readout.needsSenderRefresh || model.titleRefresh != nil
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                RigStatus(connected ? "Connected" : "Not connected", color: connected ? .green : .secondary)
                Spacer(minLength: 0)
                if canRequestRefresh {
                    Button(model.titleRefresh == nil ? "Refresh titles…" : "Refreshing titles…") {
                        confirming = true
                    }
                    .disabled(!model.canRefreshTitles)
                }
            }
            Text(service.status)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            if connected, !(1 ... 4).contains(where: { readout.freshReading($0) != nil }) {
                Text("No fresh deck data. Check djay’s OSC destination: 127.0.0.1:10000.")
                    .textSelection(.enabled)
            }
            if canRequestRefresh, let refusal = refreshRefusal(readout), refusal != model.refreshFailure {
                Text(refusal)
            }
            if let failure = model.refreshFailure {
                Label {
                    Text(failure).textSelection(.enabled)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
            }
            PerformanceServiceRetry(model: model)
        }
        .font(.callout)
    }

    private func refreshRefusal(_ readout: RigReadout) -> String? {
        if readout.playbackDetected {
            return "Playback detected. Wait until the set is over."
        }
        guard model.titleRefresh == nil else { return nil }
        if !service.isUsingBundled {
            return "DJ Rig won’t interrupt another receiver. See Recover track titles."
        }
        return model.manualTitleRefreshRefusal
    }

    private func deckTitles(_ readout: RigReadout) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(1 ... 4, id: \.self) { deck in
                if deck > 1 {
                    Divider()
                }
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("Deck \(deckLetter(deck))")
                        .fontWeight(.semibold)
                        .fixedSize()
                    Text(readout.recoveryStatus(for: deck))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 6)
                .accessibilityElement(children: .combine)
            }
        }
        .font(.callout)
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func recovery(_ readout: RigReadout) -> some View {
        if recovering || readout.needsSenderRefresh || model.titleRefresh != nil || model.refreshFailure != nil {
            DisclosureGroup("Recover track titles", isExpanded: $recovering) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(readout.recoveryInstructions)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    if compact {
                        Text("Deck titles").font(.headline)
                        deckTitles(readout)
                    }
                }
                .font(.callout)
                .padding(.top, 6)
            }
        }
    }

    private var startupSettings: some View {
        DisclosureGroup(model.automaticTitleRefreshEnabled ? "Startup refresh: On" : "Startup refresh: Off") {
            VStack(alignment: .leading, spacing: 6) {
                Toggle(
                    "Automatically refresh missing titles at startup",
                    isOn: Binding(
                        get: { model.automaticTitleRefreshEnabled },
                        set: { model.setAutomaticTitleRefresh($0) }
                    )
                )
                .disabled(model.isLocked && !model.automaticTitleRefreshEnabled)
                Text("Off by default. This setting only allows one refresh at startup, with the S8 off.")
                    .foregroundStyle(.secondary)
                Text("With DJ Rig unlocked, separate automatic checks can refresh titles after receiver loss "
                    + "or when a new load has no title while the S8 is forwarding. Any automatic refresh requires "
                    + "DJ Rig’s own receiver and fresh, stable evidence that decks A–D are stopped or empty. "
                    + "Refreshing briefly interrupts OSC for all decks.")
                    .foregroundStyle(.secondary)
                if let startupLockGuidance {
                    Text(startupLockGuidance).foregroundStyle(.secondary)
                }
            }
            .font(.callout)
            .padding(.top, 6)
        }
    }

    private var startupLockGuidance: String? {
        // The popover and the disconnected retry row already explain the lock.
        guard !compact, !model.automaticTitleRefreshEnabled, model.panels.readout.isServiceConnected else {
            return nil
        }
        return model.lockedGuidance
    }
}
