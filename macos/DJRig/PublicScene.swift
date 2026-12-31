import CoreGraphics

/// Operator-chosen audience output. Only `.countdown` is driven by the clock;
/// every other mode is an explicit manual choice the clock never overrides.
enum AudienceMode: String, CaseIterable, Sendable {
    case blackout
    case nowPlaying
    case countdown
    case visual
}

/// Only decoded pixels and permitted display text. No recording ID, path or private deck state.
struct PublicTrack: Equatable, Sendable {
    let title: String
    let artist: String
    var artwork: CGImage?

    var artworkOnly: PublicTrack? {
        artwork.map { PublicTrack(title: "", artist: "", artwork: $0) }
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.artwork === rhs.artwork && lhs.title == rhs.title && lhs.artist == rhs.artist
    }
}

/// Everything the audience surface may ever draw.
enum PublicScene: Equatable, Sendable {
    case blackout
    case nowPlaying(PublicTrack?)
    case countdown(Int)
    case celebration
    case visual
}
