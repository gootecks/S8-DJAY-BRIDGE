import AppKit
import S8Views
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct PracticeBar: View {
    @ObservedObject var model: RigModel
    @ObservedObject var workspace: RigWorkspace
    @ObservedObject private var hardware: RigHardware
    @ObservedObject private var controls: RigControls
    @Binding var document: PracticeDocument?
    @State private var error: String?
    @State private var replayError: String?
    @State private var showsReplayStartFailure = false

    init(model: RigModel, workspace: RigWorkspace, document: Binding<PracticeDocument?>) {
        self.model = model
        self.workspace = workspace
        hardware = model.hardware
        controls = model.controls
        _document = document
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            fileControls
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let document {
                if !document.cards.isEmpty {
                    cards(document)
                }
                if let duration = document.frames.last?.offset {
                    replayControls(document, duration: duration)
                }
            }
        }
        .onChange(of: replayBlocker) { blocker in
            if replayError != blocker {
                replayError = nil
            }
        }
        .alert("Couldn’t start replay", isPresented: $showsReplayStartFailure) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("DJ Rig could not pause control input. Release any held controls, then try again.")
        }
    }

    private var fileControls: some View {
        RigSection {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Label(
                        document == nil ? "No practice file open" : "Practice file open",
                        systemImage: "doc"
                    )
                    .font(.headline)
                    Text("Private practice files never load tracks.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button("Open practice…", action: openPractice)
                    .buttonStyle(.borderedProminent)
                    .fixedSize()
                    .disabled(model.isLocked)
            }
            if let guidance = model.lockedGuidance {
                Label(guidance, systemImage: "lock")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func cards(_ document: PracticeDocument) -> some View {
        RigSection("Deck cards", systemImage: "rectangle.on.rectangle") {
            HStack(spacing: 8) {
                cardMenu(document, on: .left)
                cardMenu(document, on: .right)
                Spacer(minLength: 8)
                if let practice = workspace.practice {
                    Button("Dismiss card") { workspace.dismissPractice(on: practice.side) }
                }
            }
            if let practice = workspace.practice {
                Divider()
                let side = practice.side == .left ? "Left" : "Right"
                Text("\(side) panel · Deck \(deckLetter(practice.deck)) · \(practice.card.title)")
                    .font(.headline)
                ForEach(practice.card.lines.indices, id: \.self) { index in
                    Text(practice.card.lines[index])
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if workspace.practice == nil || !canShowCard(on: .left) || !canShowCard(on: .right) {
                Text("Choose a panel showing DECK. Clear any protected-load refusal first.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func replayControls(_ document: PracticeDocument, duration: TimeInterval) -> some View {
        RigSection("Recorded replay", systemImage: "play.rectangle") {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(duration, specifier: "%.2f") s of recorded panel snapshots")
                        .font(.callout)
                        .monospacedDigit()
                    Text("Stop S8 forwarding before replay. Replay has no audio.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button("Replay on Mac") { startReplay(document) }
                    .fixedSize()
                    .disabled(model.isLocked)
            }
            Text(PracticeReplayView.audienceNotice)
                .font(.callout)
                .foregroundStyle(.secondary)
            if let replayError {
                Label("Replay unavailable. \(replayError)", systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func startReplay(_ document: PracticeDocument) {
        if model.beginReplay(document) {
            replayError = nil
        } else {
            replayError = replayBlocker
            showsReplayStartFailure = replayError == nil
        }
    }

    /// Explains observable blockers; only the model decides whether replay can start.
    private var replayBlocker: String? {
        if let guidance = model.lockedGuidance {
            return guidance
        }
        if hardware.needsRecovery {
            return "Choose Retry recovery in the status bar, then try again."
        }
        if model.showingExample {
            return "Close the offline example using Back to live."
        }
        if model.titleRefresh != nil {
            return "Wait for the track title refresh to finish."
        }
        if model.phase != .ready {
            return "Wait for DJ Rig to return to Ready."
        }
        if !hardware.isIdle {
            return "Stop S8 forwarding, then try again."
        }
        if model.retryingService {
            return "Wait for the djaykit service retry to finish."
        }
        if model.workspace.browseLoad != nil {
            return "Wait for the pending Browse load to finish."
        }
        if controls.learning {
            return "Exit Learn in Assignments, then try again."
        }
        if controls.runner.hasPendingActions {
            return "Wait for running macros to finish."
        }
        return nil
    }

    private func canShowCard(on side: PanelSide) -> Bool {
        workspace.page(side) == .deck && workspace.protectedLoads[side]?.refusedLoad == nil
    }

    private func openPractice() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.message = "Choose a private practice/1 file. No tracks will be loaded."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let guidance = model.lockedGuidance {
            error = "Practice file not opened. \(guidance)"
            return
        }
        replayError = nil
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
        .disabled(model.isLocked || !canShowCard(on: side))
    }
}
