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
                    if let hint = guidance(state) {
                        Text(hint).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                detailsButton
                hardwareAction(state)
            }
            .padding(.horizontal, compact ? 16 : 24)
            .frame(minHeight: compact ? 51 : 53)
            if compact, let hint = guidance(state) {
                Text(hint)
                    .foregroundStyle(.secondary)
                    .font(.caption)
                    .padding(.bottom, 8)
            }
        }
        .font(.callout)
        .background(.bar)
    }

    private func guidance(_ state: RigHardwareIndicator) -> String? {
        if model.showingExample {
            return "Return to live to start the S8."
        }
        if model.titleRefresh != nil {
            return "Waiting for title refresh."
        }
        if preflight.locked, state == .running {
            return "Unlock to stop. Keep Controller Editor closed."
        }
        if state == .running {
            return "Keep Controller Editor closed until the S8 stops."
        }
        if hardware.isIdle, model.canStart, failure == nil, hardware.failure == nil {
            return "Quit Controller Editor before starting."
        }
        return state == .waitingForInput ? "Move an S8 control to verify input." : nil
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
        } else if showsStop(state) {
            Button("Stop", action: model.stop)
                .disabled(!model.canStop)
                .accessibilityLabel("Stop Kontrol S8")
        }
    }

    private func showsStop(_ state: RigHardwareIndicator) -> Bool {
        switch state {
        case .stopping, .checkingRecovery, .restoring: false
        case .running: true
        default: model.canStop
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

extension RigBrowseRoute {
    var summary: String {
        switch self {
        case .none: "Both Browse knobs → djay"
        case .left: "Left Browse → DJ Rig    ·    Right Browse → djay"
        case .right: "Left Browse → djay    ·    Right Browse → DJ Rig"
        }
    }
}
