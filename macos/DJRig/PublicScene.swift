import CoreGraphics

/// Operator-chosen audience output. Only `.countdown` is driven by the clock;
/// every other mode is an explicit manual choice the clock never overrides.
enum AudienceMode: String, CaseIterable, Sendable {
    case blackout
    case nowPlaying
    case countdown
    case visual
}

/// Only decoded pixels, permitted display text and presentation data. No recording ID or path.
struct PublicTrack: Equatable, Sendable {
    let title: String
    let artist: String
    var artwork: CGImage?
    var weight: Double = 1
    var deck: Int?
    /// Additional layers in deck order. Companions never have companions of their own.
    var companions: [PublicTrack] = []

    var artworkOnly: PublicTrack? {
        artwork.map { PublicTrack(title: "", artist: "", artwork: $0, weight: weight, deck: deck) }
    }

    var opacity: Double {
        weight.isFinite ? min(1, max(0, weight)) : 0
    }

    var visibleLayers: [PublicTrack] {
        var visible: [PublicTrack] = []
        if opacity > 0 {
            visible.append(self)
        }
        visible.append(contentsOf: companions.lazy.filter { $0.opacity > 0 })
        return visible
    }

    func matchesContent(of other: Self) -> Bool {
        artwork === other.artwork && title == other.title && artist == other.artist && deck == other.deck
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.matchesContent(of: rhs) && lhs.weight == rhs.weight && lhs.companions == rhs.companions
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
