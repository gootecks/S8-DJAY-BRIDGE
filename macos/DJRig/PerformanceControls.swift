import SwiftUI

/// Pinned outside the monitor's scrolling content; faults remain visible without opening diagnostics.
@MainActor
struct PerformanceControls: View {
    @ObservedObject var model: RigModel
    @ObservedObject var hardware: RigHardware
    @ObservedObject var preflight: RigPreflightMonitor
    let failure: String?
    let requestStart: () -> Void
    let openSetup: (PerformanceTab) -> Void
    let compact: Bool
    @State private var showsDetails = false

    var body: some View {
        let warnings = hardware.runWarnings
        let failure = failure ?? hardware.failure
        let state = RigHardwareIndicator(
            phase: hardware.phase, operation: model.phase,
            needsRecovery: hardware.needsRecovery, hasWarning: failure != nil || !warnings.isEmpty
        )
        VStack(spacing: 0) {
            Divider()
            faultStrip(failure: failure, warnings: warnings, recoveryRequired: state == .recoveryRequired)
            HStack(spacing: compact ? 10 : 16) {
                footerLabel(state.title, symbol: state.symbol, tint: state.tint)
                PerformanceFeedStatus(model: model, service: model.service, compact: compact)
                Spacer(minLength: 0)
                if !compact {
                    if hardware.isIdle, model.canStart, failure == nil {
                        Text("Quit Controller Editor before starting.")
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else if state == .waitingForInput {
                        Text("Move an S8 control to verify input.")
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else if state == .running {
                        FooterAudienceStatus(manager: model.audience)
                    }
                }
                detailsButton
                hardwareAction(state)
            }
            .padding(.horizontal, compact ? 16 : 24)
            .frame(minHeight: compact ? 51 : 53)
        }
        .font(.callout)
        .background(.bar)
    }

    @ViewBuilder
    private func faultStrip(failure: String?, warnings: [String], recoveryRequired: Bool) -> some View {
        if failure != nil || recoveryRequired || !warnings.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                if let failure {
                    fault(failure)
                } else if recoveryRequired {
                    fault("NIHardwareAgent recovery is pending. Keep Controller Editor closed.")
                }
                ForEach(warnings, id: \.self) { warning in
                    fault(warning)
                }
                if recoveryRequired, preflight.locked {
                    Text("Recovery is paused while locked. Unlock in Setup to retry it.")
                        .foregroundStyle(.secondary)
                } else if !warnings.isEmpty, preflight.locked {
                    Text("To stop and troubleshoot, unlock in Setup first.")
                        .foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, compact ? 16 : 24)
            .padding(.vertical, 8)
            .background(Color.orange.opacity(0.10))
        }
    }

    private func fault(_ message: String) -> some View {
        footerLabel(message, symbol: "exclamationmark.triangle.fill", tint: .orange)
            .font(.callout.weight(.semibold))
    }

    private var detailsButton: some View {
        Button {
            showsDetails.toggle()
        } label: {
            if compact {
                Label("Session Details", systemImage: "info.circle").labelStyle(.iconOnly)
            } else {
                Label("Session Details", systemImage: "info.circle")
            }
        }
        .help("Hardware, djaykit, and deck diagnostics")
        .popover(isPresented: $showsDetails, arrowEdge: .top) {
            PerformanceDiagnostics(model: model, hardware: hardware) { tab in
                showsDetails = false
                openSetup(tab)
            }
        }
    }

    @ViewBuilder
    private func hardwareAction(_ state: RigHardwareIndicator) -> some View {
        if state == .recoveryRequired {
            if preflight.locked {
                Button("Unlock…") { openSetup(.devices) }
                    .help("Open Devices to confirm unlocking performance, then retry recovery")
            } else {
                Button(compact ? "Retry" : "Retry recovery", action: model.retryRecovery)
                    .accessibilityLabel("Retry NIHardwareAgent recovery")
                    .disabled(!model.canRetryRecovery)
            }
        } else if hardware.isIdle, state == .off || state == .attention {
            Button(action: requestStart) {
                Label("Start S8", systemImage: "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .disabled(!model.canStart)
        } else if model.canStop, state != .stopping, state != .checkingRecovery, state != .restoring {
            Button("Stop", action: model.stop)
                .accessibilityLabel("Stop Kontrol S8")
        }
    }
}

private func footerLabel(_ title: String, symbol: String, tint: Color) -> some View {
    Label {
        Text(title)
    } icon: {
        Image(systemName: symbol).foregroundStyle(tint)
    }
}

@MainActor
private struct PerformanceFeedStatus: View {
    @ObservedObject var model: RigModel
    @ObservedObject var service: RigService
    let compact: Bool

    var body: some View {
        let readout = model.panels.readout
        let connected = readout.isServiceConnected
        HStack(spacing: 8) {
            footerLabel(
                connected ? "djaykit connected" : "djaykit offline",
                symbol: connected ? "checkmark.circle.fill" : "exclamationmark.circle.fill",
                tint: connected ? .green : .orange
            )
            .help(service.status)
            if !compact {
                if readout.health == "Live", readout.hasLiveDeckData {
                    Text("Live")
                        .foregroundStyle(.secondary)
                }
                if connected, service.isUsingBundled {
                    Text("Using bundled djaykit")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .lineLimit(1)
    }
}

@MainActor
private struct FooterAudienceStatus: View {
    @ObservedObject var manager: AudienceManager

    var body: some View {
        Label(
            manager.armed ? (manager.isPreview ? "Audience preview" : "Audience armed") : "Audience off",
            systemImage: "tv"
        )
        .foregroundStyle(.secondary)
        .help(manager.outputLabel)
        .lineLimit(1)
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

@MainActor
struct LayoutStudioButton: View {
    @ObservedObject var model: RigModel
    @State private var showing = false

    var body: some View {
        Button("Layout Studio…") { showing = true }
            .help("Edit how pages are laid out on the S8 panels")
            .disabled(model.isLocked)
            .sheet(isPresented: $showing) {
                LayoutStudio(model: model, workspace: model.workspace)
            }
    }
}

extension RigBrowseRoute {
    var summary: String {
        switch self {
        case .none: "Both Browse knobs → djay"
        case .left: "Left Browse → DJ Rig    ·    Right Browse → djay"
        case .right: "Left Browse → djay    ·    Right Browse → DJ Rig"
        }
    }
}
