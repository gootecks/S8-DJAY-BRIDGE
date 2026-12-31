/// Operator-only values shown on the S8, not part of the public Audience scene.
package struct RigAudienceStatus: Equatable {
    package struct Overrides: OptionSet {
        package let rawValue: UInt8

        package init(rawValue: UInt8) {
            self.rawValue = rawValue
        }

        package static let arm = Self(rawValue: 1 << 0)
        package static let cut = Self(rawValue: 1 << 1)
        package static let visual = Self(rawValue: 1 << 2)
        package static let countdown = Self(rawValue: 1 << 3)
        package static let nowPlaying = Self(rawValue: 1 << 4)
        package static let encoders: Self = [.visual, .countdown, .nowPlaying]
    }

    package enum LayerState: String {
        case off = "OFF"
        case hidden = "ON · HIDDEN"
        case visible = "ON · VISIBLE"
    }

    package let destination: String
    package let armed: Bool
    package let cut: Bool
    package let locked: Bool
    package let visual: LayerState
    package let countdown: LayerState
    package let nowPlaying: LayerState
    package let guidance: String
    package let overrides: Overrides

    package init(
        destination: String, armed: Bool, cut: Bool, locked: Bool,
        visual: LayerState, countdown: LayerState, nowPlaying: LayerState,
        guidance: String, overrides: Overrides = []
    ) {
        self.destination = destination
        self.armed = armed
        self.cut = cut
        self.locked = locked
        self.visual = visual
        self.countdown = countdown
        self.nowPlaying = nowPlaying
        self.guidance = guidance
        self.overrides = overrides
    }
}
