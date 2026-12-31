import SwiftUI

@MainActor
struct RigMonitorUnavailable: View {
    @ObservedObject var model: RigModel
    @ObservedObject var service: RigService
    @ObservedObject var workspace: RigWorkspace
    let showExample: () -> Void
    let openTrackTitles: () -> Void

    var body: some View {
        GeometryReader { bounds in
            ScrollView {
                content.frame(maxWidth: .infinity, minHeight: bounds.size.height)
            }
        }
    }

    private var content: some View {
        let readout = model.panels.readout
        let selectedDecks = [workspace.deck(.left), workspace.deck(.right)]
        return VStack(spacing: 12) {
            Image(systemName: "waveform.badge.exclamationmark")
                .font(.system(size: 48, weight: .medium))
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text(readout.isServiceConnected ? "Waiting for deck data" : "No djaykit connection")
                .font(.largeTitle.bold())
                .accessibilityAddTraits(.isHeader)
            Text(readout.deckDataGuidance(for: selectedDecks) ?? service.status)
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Button("Connection Settings…", action: openTrackTitles)
                    .help("Open djaykit connection settings and title recovery")
                Button("Show example", action: showExample)
                    .disabled(model.isLocked)
                    .help(model.lockedGuidance ?? "Open a Mac-only example without an S8 or djaykit")
            }
            PerformanceServiceRetry(model: model)
            ForEach(selectedDecks, id: \.self) { deck in
                if readout.decks[deck]?.notice != nil || readout.lastKnownTitles[deck] != nil {
                    VStack(spacing: 3) {
                        if let notice = readout.decks[deck]?.notice {
                            Text("Deck \(deckLetter(deck)): \(notice)")
                        }
                        if let title = readout.lastKnownTitles[deck] {
                            Text("Deck \(deckLetter(deck)) last known title (unverified): \(title)")
                        }
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
    }
}
