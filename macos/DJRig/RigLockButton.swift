import SwiftUI

/// Locking is safe from the monitor. Unlocking still requires explicit confirmation in Devices.
@MainActor
struct RigLockButton: View {
    @ObservedObject var model: RigModel
    @ObservedObject var preflight: RigPreflightMonitor
    let compact: Bool
    let openSetup: (PerformanceTab) -> Void

    var body: some View {
        Button {
            if preflight.locked {
                openSetup(.devices)
            } else {
                preflight.lock()
            }
        } label: {
            Label(
                preflight.locked ? "Locked" : compact ? "Lock" : "Lock Performance",
                systemImage: preflight.locked ? "lock.fill" : "lock.open"
            )
        }
        .disabled(model.phase == .quitting)
        .accessibilityLabel(preflight.locked ? "Performance locked" : "Lock performance")
        .accessibilityHint(
            preflight.locked ? "Opens Devices to confirm unlocking." : "Prevents disruptive rig changes."
        )
        .help(preflight.locked
            ? "Controls keep working. Open Devices to confirm unlocking before editing the rig or stopping."
            : "Lock once the rig works so a stray click cannot change it mid-show.")
    }
}
