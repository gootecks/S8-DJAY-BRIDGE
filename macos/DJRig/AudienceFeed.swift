import Foundation
import S8Views

/// Private evidence for the one deck the audience scene may show.
enum AudienceFeed {
    struct Recording: Equatable {
        let deck: Int
        let load: RigReadout.ResolvedLoad
    }

    struct Selection {
        let track: PublicTrack?
        let recording: Recording?
        let expiresAt: TimeInterval
    }

    static let maxLength = 80

    private static let audioExtensions: Set<String> = [
        "mp3", "wav", "aif", "aiff", "flac", "m4a", "aac", "ogg", "alac", "mp4", "m4v", "mov", "wma", "opus"
    ]
    private static let machineFragments = [
        "://", "file:", "/users/", "/volumes/", "/library/", "/private/", "/system/", "~/", "$home/"
    ]
    private static let tokenPunctuation = CharacterSet.punctuationCharacters
        .subtracting(CharacterSet(charactersIn: "/"))

    /// djay can report transport by motion alone. Require independent mix evidence too:
    /// a raised channel and a passing crossfader route. Stem levels arrive on change.
    static func selection(readout: RigReadout, sampledAt: TimeInterval?, now: TimeInterval) -> Selection? {
        guard let sampledAt, now >= sampledAt else { return nil }
        var expiresAt = sampledAt + RigFeedState.maxObservationAge / 1000
        var onAir: Int?
        for deck in 1 ... 4 {
            guard let reading = readout.freshReading(deck), !reading.loadUnknown,
                  let age = reading.observationAgeMilliseconds else { return nil }
            expiresAt = min(expiresAt, sampledAt + (RigFeedState.maxObservationAge - age) / 1000)
            guard now < expiresAt else { return nil }
            let playing = reading.transportPlaying ?? reading.observedPlaying
            guard reading.hasLoadedTrack else {
                guard playing != true else { return nil }
                continue
            }
            guard let playing, let snapshot = readout.decks[deck], snapshot.playing == playing else { return nil }
            guard playing else { continue }
            // A moving deck explicitly excluded from the mix can be cued in headphones.
            if snapshot.coach?.audible == false {
                continue
            }
            guard onAir == nil, let coach = snapshot.coach, coach.isRoutedToMain,
                  coach.hasOpenStem != false else { return nil }
            onAir = deck
        }
        return onAir.flatMap { selection(for: $0, in: readout, expiresAt: expiresAt) }
    }

    private static func selection(for deck: Int, in readout: RigReadout, expiresAt: TimeInterval) -> Selection? {
        guard let snapshot = readout.decks[deck] else { return nil }
        let track = clean(title: snapshot.title, artist: snapshot.artist, limit: maxLength)
        let recording = readout.resolvedLoad(for: deck).map { Recording(deck: deck, load: $0) }
        guard track != nil || recording != nil else { return nil }
        return Selection(track: track, recording: recording, expiresAt: expiresAt)
    }

    static func clean(track: PublicTrack?, limit: Int) -> PublicTrack? {
        guard let track else { return nil }
        guard var cleaned = clean(title: track.title, artist: track.artist, limit: limit) else {
            return track.artworkOnly
        }
        cleaned.artwork = track.artwork
        return cleaned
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
