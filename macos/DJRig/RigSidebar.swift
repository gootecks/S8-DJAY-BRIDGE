import SwiftUI

struct RigDraftKey: PreferenceKey {
    static let defaultValue = ""

    static func reduce(value: inout String, nextValue: () -> String) {
        let next = nextValue()
        if !next.isEmpty {
            value = next
        }
    }
}

enum RigDestination: String, Identifiable {
    case monitor = "Monitor"
    case panels = "S8 Panels"
    case practice = "Practice"
    case audience = "Audience"
    case setup = "Setup"
    case mapping = "djay Mapping"
    case assignments = "Assignments"
    case shows = "Shows"
    case layoutStudio = "Layout Studio"
    case trackTitles = "Track Titles"
    case configuration = "Configuration"
    case sessionDetails = "Session Details"

    static let sessionTools: [Self] = [.practice, .audience, .sessionDetails]
    static let setupTools: [Self] = [
        .setup, .assignments, .mapping, .shows, .layoutStudio, .trackTitles, .configuration
    ]

    var id: Self {
        self
    }

    var isStage: Bool {
        self == .monitor || self == .panels
    }

    var symbol: String {
        switch self {
        case .monitor: "waveform"
        case .panels: "rectangle.split.2x1"
        case .practice: "play.rectangle"
        case .audience: "tv"
        case .setup: "gearshape"
        case .mapping: "pianokeys"
        case .assignments: "slider.horizontal.3"
        case .shows: "music.note.house"
        case .layoutStudio: "rectangle.3.group"
        case .trackTitles: "music.note.list"
        case .configuration: "switch.2"
        case .sessionDetails: "info.circle"
        }
    }
}

struct RigSidebar: View {
    let destination: RigDestination
    let select: (RigDestination) -> Void
    let locked: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 5) {
                section("Session", destinations: [.monitor, .panels] + RigDestination.sessionTools)
                section("Setup", destinations: RigDestination.setupTools)
                    .padding(.top, 12)
            }
            .padding(10)
        }
        .frame(width: 176)
        .background(.bar)
        .accessibilityLabel("DJ Rig sidebar")
    }

    private func section(_ title: String, destinations: [RigDestination]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.callout.bold())
                .foregroundStyle(.secondary)
                .padding(.leading, 9)
                .accessibilityAddTraits(.isHeader)
            ForEach(destinations) { item in
                Button {
                    select(item)
                } label: {
                    Label(item.rawValue, systemImage: item.symbol)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            Color.accentColor.opacity(destination == item ? 0.18 : 0),
                            in: RoundedRectangle(cornerRadius: 7)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(destination == item ? .isSelected : [])
                .disabled(item == .layoutStudio && locked)
            }
        }
    }
}
