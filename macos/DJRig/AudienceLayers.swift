/// Operator selections independent of which layers are currently eligible to draw.
struct AudienceLayers: OptionSet, Sendable, Hashable {
    let rawValue: Int

    static let visual = Self(rawValue: 1 << 0)
    static let countdown = Self(rawValue: 1 << 1)
    static let nowPlaying = Self(rawValue: 1 << 2)
}
