import SwiftUI

/// Layout, start/stop, recovery and setup controls. Everything that changes the rig honours the lock.
@MainActor
struct PerformanceControls: View {
    @ObservedObject var model: RigModel
    @ObservedObject var hardware: RigHardware
    @ObservedObject var preflight: RigPreflightMonitor
    let failure: String?
    let requestStart: () -> Void
    let openSetup: (PerformanceTab) -> Void

    var body: some View {
        let layout = Binding(
            get: { model.layout },
            set: { model.chooseLayout($0) }
        )
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("S8 layout", selection: layout) {
                    ForEach(RigLayout.allCases, id: \.self) { layout in
                        Text(layout.name).tag(layout)
                    }
                }
                .fixedSize()
                .disabled(!model.canChangeLayout)
                Spacer()
                Button("Setup…") { openSetup(.devices) }
                    .help("Check devices, assign controls and manage shows")
                LayoutStudioButton(model: model, workspace: model.workspace)
                AudienceButton(manager: model.audience)
                if model.canRetryRecovery {
                    Button("Retry recovery", action: model.retryRecovery)
                }
                Button("Stop", action: model.stop)
                    .disabled(!model.canStop)
                Button("Start S8", action: requestStart)
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canStart)
            }
            PerformanceLockBar(model: model, preflight: preflight, openSetup: openSetup)
            if model.phase == .ready, hardware.isIdle {
                NativeBrowseToggle(model: model, workspace: model.workspace)
            }
            if let failure {
                Label(failure, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                if preflight.locked, hardware.needsRecovery {
                    Text("Recovery is paused while locked. Unlock in Setup to retry it.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Shows the lock and offers the safe direction (lock) directly. Unlocking always goes through setup,
/// where the operator confirms it explicitly.
@MainActor
private struct PerformanceLockBar: View {
    @ObservedObject var model: RigModel
    @ObservedObject var preflight: RigPreflightMonitor
    let openSetup: (PerformanceTab) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: preflight.locked ? "lock.fill" : "lock.open")
                .foregroundStyle(preflight.locked ? Color.orange : Color.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(preflight.locked ? "Performance locked" : "Setup mode")
                    .font(.subheadline.weight(.semibold))
                Text(preflight.locked
                    ? "Controls keep working. Stop, layout, native Browse, profile and mapping changes are paused."
                    : "Lock once the rig works, so a stray click cannot change it mid-show.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if preflight.locked {
                Button("Unlock…") { openSetup(.devices) }
            } else {
                Button("Lock performance") { preflight.lock() }
                    .disabled(model.phase == .quitting)
            }
        }
        .padding(12)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
    }
}

/// Offers a retry when the djaykit feed is gone; the supervisor stops trying after repeated failures.
@MainActor
struct PerformanceServiceRetry: View {
    @ObservedObject var model: RigModel

    var body: some View {
        if !model.panels.readout.isServiceConnected {
            HStack {
                Button(model.retryingService ? "Retrying…" : "Retry djaykit service", action: model.retryService)
                    .disabled(!model.canRetryService)
                if let guidance = model.lockedGuidance {
                    Text(guidance).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Opens the private audience controls. Deliberately never disabled: blanking the public scene must stay
/// reachable under the performance lock and in every phase.
struct AudienceButton: View {
    @ObservedObject var manager: AudienceManager
    @State private var showing = false

    var body: some View {
        Button("Audience…") { showing = true }
            .help("Control the public audience scene: countdown, Now Playing and blackout")
            .sheet(isPresented: $showing) {
                VStack(spacing: 0) {
                    AudienceView(manager: manager)
                    Divider()
                    HStack {
                        Spacer()
                        Button("Done") { showing = false }
                            .keyboardShortcut(.defaultAction)
                    }
                    .padding(12)
                }
            }
    }
}

struct LayoutStudioButton: View {
    @ObservedObject var model: RigModel
    @ObservedObject var workspace: RigWorkspace
    @State private var showing = false

    var body: some View {
        Button("Layout Studio…") { showing = true }
            .help("Edit how pages are laid out on the S8 panels")
            .disabled(model.isLocked)
            .sheet(isPresented: $showing) {
                LayoutStudio(
                    // Edits made after the lock engages are dropped by the model.
                    document: Binding(
                        get: { workspace.layoutDocument },
                        set: { model.setLayoutDocument($0) }
                    ),
                    sample: workspace.input(.left, decks: model.panels.readout.decks)
                )
            }
    }
}

/// Opt-in: the bridge consumes Browse and display presses itself. Changeable only while the S8 is stopped.
struct NativeBrowseToggle: View {
    @ObservedObject var model: RigModel
    @ObservedObject var workspace: RigWorkspace
    @State private var confirming = false

    var body: some View {
        let binding = Binding(
            get: { workspace.native },
            set: { enabled in
                if enabled {
                    confirming = true
                } else {
                    model.setNative(false)
                }
            }
        )
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Native Browse on S8", isOn: binding)
                .disabled(!model.canChangeLayout)
            Text("Off: the S8 keeps its normal djay mapping. On: the next Start S8 uses the Browse knob "
                + "and display buttons only to move through DJ Rig lists. It never loads a track.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let guidance = model.lockedGuidance {
                Text(guidance).font(.caption).foregroundStyle(.secondary)
            }
        }
        .alert("Turn on native Browse?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) {}
            Button("Turn On") { model.setNative(true) }
        } message: {
            Text("When you next start the S8, DJ Rig takes over the Browse knob, its press, and the display "
                + "buttons for panel lists. djay will no longer receive them. "
                + "Nothing changes until you choose Start S8.")
        }
    }
}
