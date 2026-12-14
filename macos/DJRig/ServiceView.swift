import SwiftUI

@MainActor
struct ServiceView: View {
    @ObservedObject var service: RigService
    let readout: RigReadout
    @State private var recovering = false

    var body: some View {
        let connected = readout.isServiceConnected
        let waiting = connected && !readout.hasLiveDeckData
        VStack(alignment: .leading, spacing: 4) {
            Text("djaykit service").font(.subheadline.weight(.semibold))
            Text(connected ? "Connection: Connected" : "Connection: Not connected")
                .font(.callout.weight(.semibold))
            Text(service.status).font(.callout).foregroundStyle(.secondary)
            if waiting {
                Text("No fresh deck data. Check djay’s OSC destination: 127.0.0.1:10000.")
                    .font(.callout)
            }
            if recovering || waiting || readout.needsTitleRecovery {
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
