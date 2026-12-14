import Foundation

/// The only words the audience ever sees. `lines(for:)` is exactly what the renderer draws, so tests can
/// assert public text without reading pixels.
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

    /// Text drawn for a scene, in drawing order. Blackout, visual and a track-less now-playing draw none.
    static func lines(for scene: PublicScene) -> [String] {
        switch scene {
        case .blackout, .visual:
            return []
        case let .nowPlaying(track):
            guard let fields = fields(track) else { return [] }
            return [nowPlayingLabel, fields.title, fields.artist].filter { !$0.isEmpty }
        case let .countdown(seconds):
            return [countdownText(seconds)]
        case .celebration:
            return [celebrationYear, celebrationGreeting]
        }
    }
}
