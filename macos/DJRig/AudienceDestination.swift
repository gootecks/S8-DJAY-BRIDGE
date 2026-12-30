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

/// Decides which displays may carry the public surface from one display snapshot.
struct AudienceDisplayPolicy {
    struct Setup {
        var destinations: [AudienceDestination] = []
        var issue: AudienceRejection?
    }

    private let displays: [AudienceDisplay]
    private let isAmbiguous: Bool

    init(_ displays: [AudienceDisplay]) {
        self.displays = displays
        isAmbiguous = Self.hasAmbiguousTopology(displays)
    }

    /// Duplicate ids or not exactly one primary display make the whole topology untrustworthy.
    private static func hasAmbiguousTopology(_ displays: [AudienceDisplay]) -> Bool {
        var ids = Set<UInt32>()
        var hasPrimary = false
        for display in displays {
            guard ids.insert(display.id).inserted else { return true }
            if display.isMain {
                if hasPrimary {
                    return true
                }
                hasPrimary = true
            }
        }
        return !hasPrimary
    }

    func validate(_ display: UInt32) -> AudienceVerdict {
        if isAmbiguous {
            return .rejected(.ambiguous)
        }
        guard let match = displays.first(where: { $0.id == display }) else {
            return .rejected(.missing)
        }
        return Self.verdict(for: match)
    }

    func setup() -> Setup {
        if isAmbiguous {
            return Setup(issue: .ambiguous)
        }

        var destinations: [AudienceDestination] = []
        var hasMirrorSet = false
        var hasSleepingSecondary = false
        for display in displays {
            hasMirrorSet = hasMirrorSet || display.isMirrored
            switch Self.verdict(for: display) {
            case let .safe(destination):
                destinations.append(destination)
            case .rejected(.asleep):
                hasSleepingSecondary = true
            case .rejected:
                break
            }
        }

        let issue: AudienceRejection? = if hasMirrorSet {
            .mirrored
        } else if hasSleepingSecondary {
            .asleep
        } else if destinations.isEmpty {
            .missing
        } else {
            nil
        }
        destinations.sort { $0.id < $1.id }
        return Setup(destinations: destinations, issue: issue)
    }

    private static func verdict(for display: AudienceDisplay) -> AudienceVerdict {
        if display.isMain {
            return .rejected(.primary)
        }
        if display.isMirrored {
            return .rejected(.mirrored)
        }
        if display.isAsleep {
            return .rejected(.asleep)
        }
        return .safe(AudienceDestination(id: display.id, name: display.name))
    }
}
