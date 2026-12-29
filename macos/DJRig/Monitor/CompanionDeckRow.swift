import SwiftUI

struct CompanionDeckRow: View {
    let deck: MonitorDeck

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 13) {
                Text(deck.letter)
                    .font(.system(.title2, design: .rounded).bold())
                    .foregroundStyle(deck.tint)
                    .frame(width: 34, height: 34)
                    .background(deck.tint.opacity(0.14), in: Circle())
                    .accessibilityLabel("Deck \(deck.letter)")
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Image(systemName: deck.statusIcon)
                            .font(.caption)
                            .foregroundStyle(deck.tint)
                            .accessibilityLabel(deck.status)
                            .help(deck.status)
                        Text(deck.title)
                            .font(.title3.bold())
                            .lineLimit(1)
                            .help(deck.title)
                    }
                    if let detail = deck.warning ?? deck.artist {
                        Text(detail)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .help(deck.warning == nil ? detail : deck.warningHelp)
                    }
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(deck.remaining)
                        .font(.system(.title, design: .rounded).weight(.semibold))
                        .monospacedDigit()
                        .accessibilityLabel("Remaining time: \(deck.remaining)")
                    Text("\(deck.bpm ?? "—") BPM · \(deck.key ?? "—")")
                        .foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            MonitorProgress(value: deck.progress, tint: deck.tint)
        }
        .padding(.horizontal, 21)
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .help(deck.source)
    }
}
