enum AudienceLayout: String, CaseIterable, Sendable {
    case fixed
    case dominant
    case split
    case follow

    var label: String {
        switch self {
        case .fixed: "Fixed"
        case .dominant: "Dominant"
        case .split: "Split"
        case .follow: "Follow Faders"
        }
    }
}
