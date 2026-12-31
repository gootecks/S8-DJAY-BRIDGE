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

    private static let mediaExtensions: Set<String> = [
        "3gp", "aac", "ac3", "aif", "aifc", "aiff", "alac", "ape", "asf", "au", "avi", "caf", "dff", "dsf",
        "eac3", "flac", "flv", "m2ts", "m4a", "m4b", "m4p", "m4v", "mid", "midi", "mkv", "mov", "mp2",
        "mp3", "mp4", "mpa", "mpeg", "mpg", "mts", "mxf", "oga", "ogg", "ogv", "opus", "qt", "ra", "ram", "rf64", "rm",
        "rmvb", "snd", "tak", "ts", "vob", "wav", "wave", "weba", "webm", "wma", "wmv", "wv"
    ]
    private static let machineFragments = [
        "://", "/users/", "/volumes/", "/library/", "/private/", "/system/", "~/", "$home/"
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
              let mix = mix(coach, route: route) else { return nil }
        let expiresAt = sampledAt + (RigFeedState.maxObservationAge - age) / 1000
        guard now < expiresAt else { return nil }
        let title = clean(snapshot.title)
        let recording = readout.resolvedLoad(for: deck).map { Recording(deck: deck, load: $0) }
        guard title != nil || recording != nil else { return nil }
        let track = PublicTrack(
            title: title ?? "", artist: clean(snapshot.artist) ?? "", weight: mix.weight,
            deck: deck, lineFader: mix.lineFader
        )
        return Layer(track: track, recording: recording, expiresAt: expiresAt)
    }

    private static func mix(_ coach: DeckCoach, route: AudienceRoute) -> (weight: Double, lineFader: Double)? {
        // Explicit silence still vetoes closed-fader jitter. Legacy unknown is not a route measurement.
        guard let line = coach.lineFader, line > 0, coach.audible != false,
              coach.hasOpenStem != false, coach.stemRoutingBlocked != true else { return nil }
        if route == .through {
            return (line, line)
        }
        guard let position = coach.crossfader else { return nil }
        let weight = line * min(1, 2 * (route == .left ? 1 - position : position))
        return weight > 0 ? (weight, line) : nil
    }

    static func clean(track: PublicTrack?, limit: Int) -> PublicTrack? {
        track?.mapLayers { layer in
            let title = clean(layer.title, limit: limit)
            // A rejected supplied title is not approved artist-only data. The feed uses an empty
            // title only after the deck independently proves its load and route.
            let artist = title != nil || layer.title.isEmpty ? clean(layer.artist, limit: limit) : nil
            guard title != nil || artist != nil || layer.artwork != nil else { return nil }
            return PublicTrack(
                title: title ?? "", artist: artist ?? "", artwork: layer.artwork, weight: layer.weight,
                deck: layer.deck, lineFader: layer.lineFader
            )
        }
    }

    /// Plain display text, or nil when the value is empty or looks like a path, URL or file name.
    static func clean(_ raw: String?, limit: Int = maxLength) -> String? {
        guard let raw else { return nil }
        var scalars = String.UnicodeScalarView()
        var hasObscuringScalars = false
        for scalar in raw.unicodeScalars {
            if !hasObscuringScalars {
                hasObscuringScalars = canObscureMachineText(scalar)
            }
            if scalar.value == 0x200C || scalar.value == 0x200D {
                scalars.append(scalar) // Orthographic joiners (and emoji ZWJ sequences) are display text.
                continue
            }
            switch scalar.properties.generalCategory {
            case .control, .format, .surrogate, .privateUse, .unassigned, .lineSeparator, .paragraphSeparator,
                 .spaceSeparator:
                scalars.append(" ")
            default:
                scalars.append(scalar)
            }
        }
        let text = String(scalars).split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        guard !text.isEmpty, !looksMachineSpecific(text),
              !hasObscuringScalars || hasSafeUnobscuredText(raw) else { return nil }
        guard text.count > limit else { return text }
        return String(text.prefix(limit - 1)) + "…"
    }

    /// Check a second spelling with invisible noise removed, without changing legitimate display text.
    private static func hasSafeUnobscuredText(_ raw: String) -> Bool {
        var scalars = String.UnicodeScalarView()
        for scalar in raw.unicodeScalars where !canObscureMachineText(scalar) {
            scalars.append(scalar)
        }
        let unobscured = String(scalars)
        return unobscured.contains(where: { !$0.isWhitespace }) && !looksMachineSpecific(unobscured)
    }

    private static func canObscureMachineText(_ scalar: Unicode.Scalar) -> Bool {
        if scalar.properties.isDefaultIgnorableCodePoint {
            return true
        }
        switch scalar.properties.generalCategory {
        case .control, .format, .surrogate, .privateUse, .unassigned:
            return !scalar.properties.isWhitespace
        default:
            return false
        }
    }

    private static func looksMachineSpecific(_ text: String) -> Bool {
        let lower = text.lowercased()
        if lower.hasPrefix("/") || lower.contains("\\") || machineFragments.contains(where: { lower.contains($0) }) {
            return true
        }
        // A scheme can follow punctuation, but the suffix of a word like “Profile:” is not a scheme.
        if lower.contains("file:"), lower.range(of: #"(?<![a-z0-9+.-])file:"#, options: .regularExpression) != nil {
            return true
        }
        return lower.split(whereSeparator: \.isWhitespace).contains { word in
            let token = word.trimmingCharacters(in: tokenPunctuation)
            if token.hasPrefix("www.") || (token.hasPrefix("/") && token.count > 1) || token.contains(":/") {
                return true
            }
            // Keep ordinary names such as AC/DC, but not multi-component relative paths.
            if let slash = token.firstIndex(of: "/"), token[token.index(after: slash)...].contains("/") {
                return true
            }
            guard let dot = token.lastIndex(of: ".") else { return false }
            return mediaExtensions.contains(String(token[token.index(after: dot)...]))
        }
    }
}
