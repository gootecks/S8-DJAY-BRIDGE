import AppKit
import S8Views
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct PracticeBar: View {
    @ObservedObject var model: RigModel
    @ObservedObject var workspace: RigWorkspace
    @Binding var document: PracticeDocument?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button("Open practice…", action: openPractice)
                    .disabled(model.isLocked)
                if let document {
                    if !document.cards.isEmpty {
                        cardMenu(document, on: .left)
                        cardMenu(document, on: .right)
                    }
                    if let practice = workspace.practice {
                        Button("Dismiss card") { workspace.dismissPractice(on: practice.side) }
                    }
                    if !document.frames.isEmpty {
                        Button("Replay on Mac") {
                            if model.beginReplay(document) {
                                error = nil
                            } else {
                                error = """
                                Unlock, stop S8 forwarding, finish recovery and close the example. \
                                Exit Learn and release controls. Wait for Ready and for service retries, \
                                title refreshes, loads and macros to finish.
                                """
                            }
                        }
                        .disabled(model.isLocked)
                    }
                }
                Spacer()
                Text("Private · No auto-load").foregroundStyle(.secondary)
            }
            if let error {
                Text(error).foregroundStyle(.orange)
            } else if let card = workspace.practice?.card {
                Text(card.lines.joined(separator: " · ")).font(.callout)
            } else if let document, !document.cards.isEmpty {
                Text("Choose DECK to show a card on that panel.").font(.caption)
            }
        }
    }

    private func openPractice() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.message = "Choose a private practice/1 file. No tracks will be loaded."
        guard panel.runModal() == .OK, let url = panel.url, !model.isLocked else { return }
        if let practice = workspace.practice {
            workspace.dismissPractice(on: practice.side)
        }
        do {
            document = try PracticeDocument.load(url)
            error = nil
        } catch {
            document = nil
            self.error = error.localizedDescription
        }
    }

    private func cardMenu(_ document: PracticeDocument, on side: PanelSide) -> some View {
        Menu(side == .left ? "Left card" : "Right card") {
            ForEach(document.cards.indices, id: \.self) { index in
                let card = document.cards[index]
                Button("\(card.title) · \(card.lines.joined(separator: " · "))") {
                    error = nil
                    workspace.showPractice(card, on: side, at: ProcessInfo.processInfo.systemUptime)
                }
            }
        }
        .fixedSize()
        .disabled(model.isLocked || workspace.page(side) != .deck || workspace.protectedLoads[side]?.refusedLoad != nil)
    }
}

@MainActor
struct PracticeReplayView: View {
    @ObservedObject var replay: PracticeReplay
    let back: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("REPLAY · Private previews only").font(.title.bold())
                Spacer()
                Button("Back to live", action: back)
            }
            HStack {
                Picker("Speed", selection: Binding(get: { replay.speed }, set: { replay.changeSpeed($0) })) {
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
                if replay.ended {
                    Text("End of replay")
                } else {
                    Text("Frame at \(replay.frame.offset, specifier: "%.2f") s").monospacedDigit()
                }
            }
            HStack {
                PagePicture(input: replay.preview(on: .left)).equatable()
                PagePicture(input: replay.preview(on: .right)).equatable()
            }
            Text("Recorded snapshots only. No audio or live controls. Audience output follows live data.")
                .foregroundStyle(.secondary)
        }
        .padding(24)
    }
}
