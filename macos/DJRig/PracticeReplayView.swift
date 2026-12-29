import S8Views
import SwiftUI

@MainActor
struct PracticeReplayView: View {
    static let audienceNotice = "If armed, Audience stays active and can still show shared live titles and artists."

    @ObservedObject var replay: PracticeReplay
    let back: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    RigHeading("Practice replay", systemImage: "play.rectangle")
                    Text("Recorded snapshots only. No audio or live controls.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Text(Self.audienceNotice)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Button("Back to live", action: back)
                    .buttonStyle(.borderedProminent)
                    .fixedSize()
            }
            playbackControls
            ScrollView {
                HStack(alignment: .top, spacing: 12) {
                    panelPreview(.left)
                    panelPreview(.right)
                }
            }
        }
        .padding(20)
    }

    private var playbackControls: some View {
        RigSection {
            HStack(spacing: 10) {
                Picker("Speed", selection: Binding(get: { replay.speed }, set: replay.changeSpeed)) {
                    ForEach(PracticeReplay.Speed.allCases, id: \.self) { speed in
                        Text("\(speed.rawValue)×").tag(speed)
                    }
                }
                .pickerStyle(.segmented)
                .fixedSize()
                Button("Restart") { replay.seek(to: 0) }
                if !replay.transitions.isEmpty {
                    Menu("Seek transition") {
                        ForEach(replay.transitions, id: \.self) { index in
                            Button(replay.transitionLabel(at: index)) { replay.seek(to: index) }
                        }
                    }
                    .fixedSize()
                }
                Spacer(minLength: 8)
                Group {
                    if replay.ended {
                        Text("End of replay")
                    } else {
                        Text("Frame at \(replay.frame.offset, specifier: "%.2f") s")
                    }
                }
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }
        }
    }

    private func panelPreview(_ side: PanelSide) -> some View {
        let input = replay.preview(on: side)
        return VStack(alignment: .leading, spacing: 8) {
            Text(side == .left ? "Left panel" : "Right panel")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            PagePicture(input: input).equatable()
        }
        .frame(maxWidth: .infinity)
    }
}
