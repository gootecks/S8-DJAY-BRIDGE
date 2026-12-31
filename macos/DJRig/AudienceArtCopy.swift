import Foundation

/// Text drawn by the scene renderer, excluding any lettering baked into artwork.
enum AudienceArtCopy {
    static let nowPlayingLabel = "NOW PLAYING"
    static let celebrationYear = "2027"
    static let celebrationGreeting = "HAPPY NEW YEAR"
    static let maxFieldLength = 120

    /// Clean public text: control characters removed, whitespace collapsed and trimmed, length bounded.
    static func sanitized(_ text: String) -> String {
        let scalars = text.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) ? " " : Character($0) }
        let collapsed = String(scalars).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return String(collapsed.prefix(maxFieldLength))
    }

    /// Title and artist after sanitising; nil when both are empty so nothing blank is announced.
    static func fields(_ track: PublicTrack?) -> (title: String, artist: String)? {
        guard let track else { return nil }
        let title = sanitized(track.title)
        let artist = sanitized(track.artist)
        return title.isEmpty && artist.isEmpty ? nil : (title, artist)
    }

    static func countdownText(_ seconds: Int) -> String {
        let total = max(0, seconds)
        if total >= 3600 {
            return String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
        }
        if total >= 60 {
            return String(format: "%d:%02d", total / 60, total % 60)
        }
        return String(total)
    }

    /// Scene text in drawing order. Blackout, visual and art-only Now Playing draw none.
    static func lines(for scene: PublicScene) -> [String] {
        switch scene {
        case .blackout, .visual:
            []
        case let .nowPlaying(track):
            (track?.visibleLayers ?? []).flatMap { layer -> [String] in
                guard let fields = fields(layer) else { return [] }
                return [nowPlayingLabel, fields.title, fields.artist].filter { !$0.isEmpty }
            }
        case let .countdown(seconds):
            [countdownText(seconds)]
        case .celebration:
            [celebrationYear, celebrationGreeting]
        }
    }
}
