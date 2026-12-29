import SwiftUI

/// The operator-facing phase, independent of diagnostic prose or the agent restore obligation during a run.
enum RigHardwareIndicator: Equatable {
    case off, starting, waitingForInput, running, stopping, checkingRecovery, restoring, recoveryRequired, attention

    init(phase: RigHardware.Phase, operation: RigModel.Phase, needsRecovery: Bool, hasWarning: Bool) {
        if operation == .quitting {
            self = phase == .recovering ? .restoring : .stopping
            return
        }
        switch phase {
        case .preparing, .starting: self = .starting
        case .waitingForInput: self = hasWarning ? .attention : .waitingForInput
        case .running: self = hasWarning ? .attention : .running
        case .readFailed: self = .attention
        case .stopping: self = .stopping
        case .recovering: self = needsRecovery ? .restoring : .checkingRecovery
        case .idle: self = Self.idle(operation: operation, needsRecovery: needsRecovery, hasWarning: hasWarning)
        }
    }

    private static func idle(operation: RigModel.Phase, needsRecovery: Bool, hasWarning: Bool) -> Self {
        switch operation {
        case .starting: .starting
        case .stopping, .quitting: .stopping
        case .recovering: .checkingRecovery
        case .ready: needsRecovery ? .recoveryRequired : hasWarning ? .attention : .off
        }
    }

    var title: String {
        switch self {
        case .off: "Kontrol S8 off"
        case .starting: "Starting S8…"
        case .waitingForInput: "Waiting for S8 input"
        case .running: "Kontrol S8 running"
        case .stopping: "Stopping S8…"
        case .checkingRecovery: "Checking NI recovery…"
        case .restoring: "Restoring NI agent…"
        case .recoveryRequired: "NI recovery required"
        case .attention: "S8 needs attention"
        }
    }

    var symbol: String {
        switch self {
        case .off: "circle.dashed"
        case .starting, .waitingForInput, .stopping, .checkingRecovery, .restoring: "hourglass"
        case .running: "checkmark.circle.fill"
        case .recoveryRequired, .attention: "exclamationmark.triangle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .running: .green
        case .recoveryRequired, .attention: .orange
        default: .secondary
        }
    }
}
