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
        "://", "file:", "/users/", "/volumes/", "/library/", "/private/", "/system/", "~/", "$home/"
    ]
    private static let tokenPunctuation = CharacterSet.punctuationCharacters
        .subtracting(CharacterSet(charactersIn: "/"))

    /// The track of the single deck that is confirmed playing and fresh, or nil.
    ///
    /// `sampledAt` and `now` are monotonic uptimes in seconds, as for `PerformanceEvidence`. Every other deck
    /// must be freshly confirmed not playing or empty. Missing, stale and unknown decks are ambiguous.
    static func track(readout: RigReadout, sampledAt: TimeInterval?, now: TimeInterval) -> PublicTrack? {
        guard let sampledAt, now >= sampledAt else { return nil }
        let sampleAge = (now - sampledAt) * 1000
        var playing: Int?
        for deck in 1 ... 4 {
            guard let reading = readout.deckReadings[deck], !reading.loadUnknown else { return nil }
            if !reading.hasLoadedTrack {
                guard reading.observedPlaying != true, let age = reading.observationAgeMilliseconds, age >= 0,
                      age + sampleAge < RigFeedState.maxObservationAge else { return nil }
                continue
            }
            guard let state = PerformanceEvidence.playing(
                deck: deck, readout: readout, sampledAt: sampledAt, now: now
            ) else { return nil }
            guard state else { continue }
            guard playing == nil else { return nil }
            playing = deck
        }
        guard let playing, let snapshot = readout.decks[playing] else { return nil }
        return clean(title: snapshot.title, artist: snapshot.artist, limit: maxLength)
    }

    static func clean(track: PublicTrack?, limit: Int) -> PublicTrack? {
        guard let track else { return nil }
        return clean(title: track.title, artist: track.artist, limit: limit)
    }

    private static func clean(title: String?, artist: String?, limit: Int) -> PublicTrack? {
        guard let title = clean(title, limit: limit) else { return nil }
        return PublicTrack(title: title, artist: clean(artist, limit: limit) ?? "")
    }

    /// Plain display text, or nil when the value is empty or looks like a path, URL or file name.
    static func clean(_ raw: String?, limit: Int = maxLength) -> String? {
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
        guard text.count > limit else { return text }
        return String(text.prefix(limit - 1)) + "…"
    }

    private static func looksMachineSpecific(_ text: String) -> Bool {
        let lower = text.lowercased()
        if lower.hasPrefix("/") || lower.contains("\\") || machineFragments.contains(where: { lower.contains($0) }) {
            return true
        }
        return lower.split(separator: " ").contains { word in
            let token = word.trimmingCharacters(in: tokenPunctuation)
            if token.hasPrefix("www.") || (token.hasPrefix("/") && token.count > 1) || token.contains(":/") {
                return true
            }
            // Keep ordinary names such as AC/DC, but not multi-component relative paths.
            if let slash = token.firstIndex(of: "/"), token[token.index(after: slash)...].contains("/") {
                return true
            }
            guard let dot = token.lastIndex(of: ".") else { return false }
            return audioExtensions.contains(String(token[token.index(after: dot)...]))
        }
    }
}
