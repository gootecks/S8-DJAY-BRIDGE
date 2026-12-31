import Foundation
import S8Views

/// Private evidence for each deck the audience scene may show.
enum AudienceFeed {
    struct Recording: Equatable {
        let deck: Int
        let load: RigReadout.ResolvedLoad
    }

    struct Layer {
        let track: PublicTrack
        let recording: Recording?
        let expiresAt: TimeInterval
    }

    struct Selection {
        let layers: [Layer]
        let checkedAt: TimeInterval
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

    /// A deck must independently prove transport, a raised channel and a passing route.
    /// Missing stem levels are normal until Neural Mix reports a change.
    static func selection(
        readout: RigReadout, sampledAt: TimeInterval?, now: TimeInterval, routes: [Int: AudienceRoute]
    ) -> Selection? {
        guard let sampledAt, now >= sampledAt else { return nil }
        let layers = (1 ... 4).compactMap { deck in
            routes[deck].flatMap { layer(for: deck, in: readout, sampledAt: sampledAt, now: now, route: $0) }
        }
        return layers.isEmpty ? nil : Selection(layers: layers, checkedAt: now)
    }

    private static func layer(
        for deck: Int, in readout: RigReadout, sampledAt: TimeInterval, now: TimeInterval, route: AudienceRoute
    ) -> Layer? {
        guard let reading = readout.freshReading(deck), !reading.loadUnknown, reading.hasLoadedTrack,
              (reading.transportPlaying ?? reading.observedPlaying) == true,
              let age = reading.observationAgeMilliseconds,
              let snapshot = readout.decks[deck], snapshot.playing, let coach = snapshot.coach,
              let weight = weight(coach, route: route) else { return nil }
        let expiresAt = sampledAt + (RigFeedState.maxObservationAge - age) / 1000
        guard now < expiresAt else { return nil }
        let title = clean(snapshot.title)
        let recording = readout.resolvedLoad(for: deck).map { Recording(deck: deck, load: $0) }
        guard title != nil || recording != nil else { return nil }
        let track = PublicTrack(
            title: title ?? "", artist: title == nil ? "" : clean(snapshot.artist) ?? "", weight: weight, deck: deck
        )
        return Layer(track: track, recording: recording, expiresAt: expiresAt)
    }

    private static func weight(_ coach: DeckCoach, route: AudienceRoute) -> Double? {
        // Explicit silence still vetoes closed-fader jitter. Legacy unknown is not a route measurement.
        guard let line = coach.lineFader, line > 0, coach.audible != false,
              coach.hasOpenStem != false, coach.stemRoutingBlocked != true else { return nil }
        if route == .through {
            return line
        }
        guard let position = coach.crossfader else { return nil }
        let weight = line * min(1, 2 * (route == .left ? 1 - position : position))
        return weight > 0 ? weight : nil
    }

    static func clean(track: PublicTrack?, limit: Int) -> PublicTrack? {
        guard let track else { return nil }
        var first = cleanLayer(track, limit: limit)
        for companion in track.companions {
            guard let cleaned = cleanLayer(companion, limit: limit) else { continue }
            if first == nil {
                first = cleaned
            } else {
                first?.companions.append(cleaned)
            }
        }
        return first
    }

    private static func cleanLayer(_ track: PublicTrack, limit: Int) -> PublicTrack? {
        let title = clean(track.title, limit: limit)
        guard title != nil || track.artwork != nil else { return nil }
        return PublicTrack(
            title: title ?? "", artist: title == nil ? "" : clean(track.artist, limit: limit) ?? "",
            artwork: track.artwork, weight: track.weight, deck: track.deck
        )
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
