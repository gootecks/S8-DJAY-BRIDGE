import Foundation

/// Chooses the one track the audience scene may show, from private live playback evidence.
///
/// The result is only a candidate: the audience manager still requires the operator's explicit opt-in.
/// Anything stale, inferred, unknown, mixed between decks or carrying machine-specific text yields nil,
/// so the public surface falls back to its generated artwork instead of a guess.
enum AudienceFeed {
    static let maxLength = 80

    private static let audioExtensions: Set<String> = [
        "mp3", "wav", "aif", "aiff", "flac", "m4a", "aac", "ogg", "alac", "mp4", "m4v", "mov", "wma", "opus"
    ]
    private static let machineFragments = [
        "://", "file:", "/users/", "/volumes/", "/library/", "/private/", "/system/", "~/", "\\\\"
    ]

    /// The track of the single deck that is confirmed playing and fresh, or nil.
    ///
    /// `sampledAt` and `now` are monotonic uptimes in seconds, as for `PerformanceEvidence`. Every other deck
    /// must be confirmed not playing or have nothing loaded; a stale or unknown deck could be audible, so it
    /// makes the answer ambiguous rather than being ignored.
    static func track(readout: RigReadout, sampledAt: TimeInterval?, now: TimeInterval) -> PublicTrack? {
        var playing: Int?
        for deck in 1 ... 4 {
            guard let reading = readout.deckReadings[deck] else { continue }
            if let state = PerformanceEvidence.playing(deck: deck, readout: readout, sampledAt: sampledAt, now: now) {
                guard state else { continue }
                guard playing == nil else { return nil }
                playing = deck
            } else if reading.loadUnknown || reading.hasLoadedTrack {
                return nil
            }
        }
        guard let playing, let snapshot = readout.decks[playing], let title = clean(snapshot.title) else {
            return nil
        }
        return PublicTrack(title: title, artist: clean(snapshot.artist) ?? "")
    }

    /// Plain display text, or nil when the value is empty or looks like a path, URL or file name.
    static func clean(_ raw: String?) -> String? {
        guard let raw else { return nil }
        var scalars = String.UnicodeScalarView()
        for scalar in raw.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .control, .format, .surrogate, .privateUse, .unassigned, .lineSeparator, .paragraphSeparator:
                scalars.append(" ")
            case .spaceSeparator:
                scalars.append(" ")
            default:
                scalars.append(scalar)
            }
        }
        let text = String(scalars).split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        guard !text.isEmpty, !looksMachineSpecific(text) else { return nil }
        guard text.count > maxLength else { return text }
        return String(text.prefix(maxLength - 1)) + "…"
    }

    private static func looksMachineSpecific(_ text: String) -> Bool {
        let lower = text.lowercased()
        if lower.hasPrefix("/") || machineFragments.contains(where: { lower.contains($0) }) {
            return true
        }
        if let drive = lower.first, ("a" ... "z").contains(drive) {
            let tail = lower.dropFirst()
            if tail.hasPrefix(":\\") || tail.hasPrefix(":/") {
                return true
            }
        }
        guard let dot = lower.lastIndex(of: ".") else { return false }
        return audioExtensions.contains(String(lower[lower.index(after: dot)...]))
    }
}
