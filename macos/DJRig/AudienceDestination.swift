import CoreGraphics
import Foundation

/// A secondary display the operator may explicitly choose for the audience window.
struct AudienceDestination: Identifiable, Equatable {
    let id: UInt32
    let name: String
}

/// Snapshot of one online display, free of AppKit so the policy stays deterministic.
struct AudienceDisplay: Equatable {
    let id: UInt32
    let name: String
    let isMain: Bool
    let isMirrored: Bool
    let isAsleep: Bool
}

enum AudienceRejection: Equatable {
    case missing
    case primary
    case mirrored
    case asleep
    case ambiguous

    var message: String {
        switch self {
        case .missing: "That display is no longer connected."
        case .primary: "The primary display is never used for audience output."
        case .mirrored: "Mirrored displays are refused; extend the display first."
        case .asleep: "That display is asleep."
        case .ambiguous: "Display layout is ambiguous; output refused."
        }
    }
}

enum AudienceVerdict: Equatable {
    case safe(AudienceDestination)
    case rejected(AudienceRejection)
}

/// Decides which displays may carry the public surface. Never touches real displays.
enum AudienceDisplayPolicy {
    /// Duplicate ids or not exactly one primary display make the whole topology untrustworthy.
    static func isAmbiguous(_ displays: [AudienceDisplay]) -> Bool {
        let ids = Set(displays.map(\.id))
        return ids.count != displays.count || displays.filter(\.isMain).count != 1
    }

    static func validate(_ display: UInt32, in displays: [AudienceDisplay]) -> AudienceVerdict {
        if isAmbiguous(displays) {
            return .rejected(.ambiguous)
        }
        guard let match = displays.first(where: { $0.id == display }) else {
            return .rejected(.missing)
        }
        if match.isMain {
            return .rejected(.primary)
        }
        if match.isMirrored {
            return .rejected(.mirrored)
        }
        if match.isAsleep {
            return .rejected(.asleep)
        }
        return .safe(AudienceDestination(id: match.id, name: match.name))
    }

    static func destinations(_ displays: [AudienceDisplay]) -> [AudienceDestination] {
        if isAmbiguous(displays) {
            return []
        }
        return displays.sorted { $0.id < $1.id }.compactMap { item in
            if case let .safe(destination) = validate(item.id, in: displays) {
                return destination
            }
            return nil
        }
    }
}
