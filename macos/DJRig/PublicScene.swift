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
    /// Verified channel position, before the crossfader changes the effective weight.
    var lineFader: Double = 1
    /// Additional layers in deck order. Companions never have companions of their own.
    var companions: [PublicTrack] = []

    var artworkOnly: PublicTrack? {
        artwork
            .map { PublicTrack(title: "", artist: "", artwork: $0, weight: weight, deck: deck, lineFader: lineFader) }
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

    /// Apply display choices only after text has been sanitized and sharing has been checked.
    func filtered(artwork: Bool, title: Bool, artist: Bool) -> PublicTrack? {
        mapLayers { layer in
            let image = artwork ? layer.artwork : nil
            let shownTitle = title ? layer.title : ""
            let shownArtist = artist ? layer.artist : ""
            guard image != nil || !shownTitle.isEmpty || !shownArtist.isEmpty else { return nil }
            return PublicTrack(
                title: shownTitle, artist: shownArtist, artwork: image, weight: layer.weight,
                deck: layer.deck, lineFader: layer.lineFader
            )
        }
    }

    func mapLayers(_ transform: (Self) -> Self?) -> Self? {
        var first = transform(self)
        for companion in companions {
            guard let mapped = transform(companion) else { continue }
            if first == nil {
                first = mapped
            } else {
                first?.companions.append(mapped)
            }
        }
        return first
    }

    func matchesContent(of other: Self) -> Bool {
        artwork === other.artwork && title == other.title && artist == other.artist && deck == other.deck
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.matchesContent(of: rhs) && lhs.weight == rhs.weight && lhs.lineFader == rhs.lineFader
            && lhs.companions == rhs.companions
    }
}

/// Everything the audience surface may ever draw.
enum PublicScene: Equatable, Sendable {
    case blackout
    case nowPlaying(PublicTrack?)
    case countdown(Int)
    case celebration
    case visual
    case composition(AudienceComposition)

    var hasVisual: Bool {
        switch self {
        case .visual: true
        case let .composition(composition): composition.visual
        default: false
        }
    }

    var publicTrack: PublicTrack? {
        switch self {
        case let .nowPlaying(track): track
        case let .composition(composition): composition.track
        default: nil
        }
    }
}
