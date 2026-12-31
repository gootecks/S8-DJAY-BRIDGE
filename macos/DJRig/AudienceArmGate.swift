import AppKit
import Combine

/// Shared, private arming diagnosis. Log codes never include operator-facing text.
struct AudienceArmGate: Equatable {
    enum Reason: String {
        case ready
        case alreadyArmed = "already_armed"
        case locked = "performance_locked"
        case chooseDisplay = "choose_display"
        case staleSelection = "stale_selection"
        case missing = "no_extended_display"
        case mirrored, asleep, ambiguous, primary
        case openFailed = "open_failed"
        case displayLost = "display_lost"
    }

    let locked: Bool
    let armed: Bool
    let selected: UInt32?
    let eligible: [UInt32]
    let reason: Reason

    var event: RigRunLog.Event {
        .armGate(locked: locked, armed: armed, selected: selected, eligible: eligible, reason: reason.rawValue)
    }

    @MainActor
    static func observeDisplays(
        in center: NotificationCenter, onChange: @escaping @MainActor () -> Void
    ) -> AnyCancellable {
        center.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .merge(with: center.publisher(for: NSApplication.didBecomeActiveNotification))
            // Let the live window's own topology observer blank it before updating operator state.
            .receive(on: DispatchQueue.main)
            .sink { _ in MainActor.assumeIsolated { onChange() } }
    }
}

extension AudienceArmGate.Reason {
    var message: String? {
        switch self {
        case .ready, .openFailed, .displayLost: nil
        case .alreadyArmed: "Close / Stop before changing output."
        case .locked: "Unlock Performance Lock in Devices."
        case .chooseDisplay: "Choose an extended display."
        case .staleSelection: "Selection unavailable. Choose a display."
        case .missing: "No extended display. Open Displays."
        case .mirrored: "Mirroring is on. Extend in Displays."
        case .asleep: "Display asleep. Wake it, then select it."
        case .ambiguous: "Layout unclear. Set one main display."
        case .primary: "Main display refused. Choose another."
        }
    }

    init(rejection: AudienceRejection?) {
        self = switch rejection {
        case .missing, nil: .missing
        case .mirrored: .mirrored
        case .asleep: .asleep
        case .ambiguous: .ambiguous
        case .primary: .primary
        }
    }
}
