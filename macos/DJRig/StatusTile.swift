import SwiftUI

/// One part of the rig at a glance: what it is, how it is doing and, when needed, what to do next.
struct StatusTile<Accessory: View>: View {
    enum Tone {
        case good, idle, attention

        var symbol: String {
            switch self {
            case .good: "checkmark.circle.fill"
            case .idle: "circle.dotted"
            case .attention: "exclamationmark.triangle.fill"
            }
        }

        var color: Color {
            switch self {
            case .good: .green
            case .idle: .secondary
            case .attention: .orange
            }
        }
    }

    let title: String
    let status: String
    var details: [String] = []
    let tone: Tone
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: tone.symbol)
                .font(.title3)
                .foregroundStyle(tone.color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                Text(status)
                    .font(.callout.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(details, id: \.self) { detail in
                    Text(detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if Accessory.self != EmptyView.self {
                    accessory
                        .padding(.top, 3)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

extension StatusTile where Accessory == EmptyView {
    init(title: String, status: String, details: [String] = [], tone: Tone) {
        self.init(title: title, status: status, details: details, tone: tone) { EmptyView() }
    }
}
