/// Independent layers bound for the public presenter, not operator setup or private evidence.
struct AudienceComposition: Equatable, Sendable {
    let visual: Bool
    let track: PublicTrack?
    let layout: AudienceLayout
    let countdown: Int?
    let celebrating: Bool

    init(visual: Bool, track: PublicTrack?, layout: AudienceLayout, countdown: Int? = nil, celebrating: Bool = false) {
        self.visual = visual
        self.track = track
        self.layout = layout
        self.countdown = countdown
        self.celebrating = celebrating
    }
}
