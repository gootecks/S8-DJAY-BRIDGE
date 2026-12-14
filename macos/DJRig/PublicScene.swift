import Foundation

/// Operator-chosen audience output. Only `.countdown` is driven by the clock;
/// every other mode is an explicit manual choice the clock never overrides.
enum AudienceMode: String, CaseIterable, Sendable {
    case blackout
    case nowPlaying
    case countdown
    case visual
}

/// Operator-authorized title and artist. Nothing else about a track is public.
struct PublicTrack: Equatable, Sendable {
    let title: String
    let artist: String
}

/// Everything the audience surface may ever draw.
enum PublicScene: Equatable, Sendable {
    case blackout
    case nowPlaying(PublicTrack?)
    case countdown(Int)
    case celebration
    case visual
}
