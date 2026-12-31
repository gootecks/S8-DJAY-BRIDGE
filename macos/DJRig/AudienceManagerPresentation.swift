import Foundation

/// Replaceable surface so tests never open a window. `open` returns success.
struct AudiencePresenter {
    var open: (UInt32?) -> Bool
    var present: (PublicScene) -> Void
    var close: () -> Void
    var failure: () -> String
    var closeForQuit: (() -> Void)?
    var closeForLoss: (() -> Void)?
}

extension AudienceManager {
    /// True when the armed output is the windowed preview, not a real display.
    var isPreview: Bool {
        armed && display == nil
    }

    var canArm: Bool {
        !armed && !locked
    }

    var armBlocker: String? {
        armDenial?.message
    }

    var selectionIsStale: Bool {
        guard let display else { return false }
        return !output.destinations.contains { $0.id == display }
    }

    var armDenial: AudienceArmGate.Reason? {
        if armed {
            return .alreadyArmed
        }
        if locked {
            return .locked
        }
        if display != nil, !selectionIsStale {
            return nil
        }
        if !output.destinations.isEmpty {
            return display == nil ? .chooseDisplay : .staleSelection
        }
        return AudienceArmGate.Reason(rejection: output.setupIssue)
    }

    /// Time zone and latency are frozen while Performance Lock is on.
    var scheduleEditable: Bool {
        !locked && rehearsalTarget == nil
    }

    var outputLabel: String {
        guard armed else { return "OFF" }
        if display == nil {
            return "PREVIEW WINDOW on this Mac. Not the audience output."
        }
        let name = output.destinations.first { $0.id == display }?.name ?? "secondary display"
        return "LIVE on \(name)"
    }

    var targetDescription: String {
        guard let target = rehearsalTarget ?? schedule.target else { return "No valid target. Fix time zone." }
        var style = Date.FormatStyle(date: .abbreviated, time: .standard)
        style.timeZone = TimeZone(identifier: schedule.timeZoneID) ?? .current
        return target.formatted(style)
    }

    func computeRemaining(to target: Date?, at current: Date) -> Int? {
        guard let target else { return nil }
        let cue = target.addingTimeInterval(-schedule.latency)
        return max(0, Int(cue.timeIntervalSince(current).rounded(.up)))
    }

    private static let archivedLayoutPrefix = "DJRig.audience.archivedLayout."

    static func liveLayoutKey(revision: String?) -> String {
        "DJRig.audience.layout.\(revision ?? "unversioned")"
    }

    static func carryLayoutPreference(
        defaults: UserDefaults, previousLive: String?, snapshot: String, restoring: String?
    ) {
        let previousKey = liveLayoutKey(revision: previousLive)
        let outgoing = defaults.string(forKey: previousKey)
        let incoming = restoring.flatMap { defaults.string(forKey: archivedLayoutPrefix + $0) }
        // The snapshot belongs to the outgoing show, even though its ID now identifies the live state.
        defaults.set(outgoing, forKey: archivedLayoutPrefix + snapshot)
        defaults.set(incoming, forKey: liveLayoutKey(revision: snapshot))
        defaults.removeObject(forKey: previousKey)
    }

    static func pruneArchivedLayoutPreferences(defaults: UserDefaults, retaining revisions: [ShowRevision]) {
        let retained = Set(revisions.map(\.id))
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(archivedLayoutPrefix) {
            if !retained.contains(String(key.dropFirst(archivedLayoutPrefix.count))) {
                defaults.removeObject(forKey: key)
            }
        }
    }

    var visibleLayers: AudienceLayers {
        guard armed, !cutActive else { return [] }
        return Self.visibility(of: scene)
    }

    static func visibility(of scene: PublicScene) -> AudienceLayers {
        switch scene {
        case .blackout: []
        case let .nowPlaying(track): hasVisibleTrack(track) ? .nowPlaying : []
        case .countdown, .celebration: .countdown
        case .visual: .visual
        case let .composition(value):
            (value.visual ? AudienceLayers.visual : [])
                .union(hasVisibleTrack(value.track) ? .nowPlaying : [])
                .union(value.countdown != nil || value.celebrating ? .countdown : [])
        }
    }

    func audiencePresentation(
        clockScene: PublicScene, track: PublicTrack?, dominantDeck: inout Int?
    ) -> PublicScene {
        guard !cutActive else {
            dominantDeck = nil
            return .blackout
        }
        let visual = layers.contains(.visual)
        let celebrating = clockScene == .celebration
        let countdown: Int? = if case let .countdown(seconds) = clockScene {
            seconds
        } else {
            nil
        }
        let allFields = showsArtwork && showsTitle && showsArtist
        let cleaned = AudienceFeed.clean(track: track, limit: AudienceClock.maximumTextLength)
        var selected = allFields
            ? cleaned
            : cleaned?.filtered(artwork: showsArtwork, title: showsTitle, artist: showsArtist)
        if layout == .dominant {
            selected = Self.dominantLayer(in: selected, previous: dominantDeck)
        }
        if !Self.hasVisibleTrack(selected) {
            selected = nil
        }
        dominantDeck = layout == .dominant ? selected?.deck : nil
        if !visual, clockScene == .blackout {
            if let selected, layout == .fixed, allFields {
                return .nowPlaying(selected)
            }
            if selected == nil, layers.contains(.nowPlaying), showsArtwork {
                return .nowPlaying(nil)
            }
        }
        if selected == nil {
            if !visual {
                return clockScene
            }
            if clockScene == .blackout {
                return .visual
            }
        }
        return .composition(AudienceComposition(
            visual: visual, track: selected, layout: layout, countdown: countdown, celebrating: celebrating
        ))
    }

    private static func hasVisibleTrack(_ track: PublicTrack?) -> Bool {
        guard let track else { return false }
        return track.opacity > 0 || track.companions.contains { $0.opacity > 0 }
    }

    static func needsLegacyBlackout(from previous: PublicScene, to next: PublicScene) -> Bool {
        // The host withdraws composition layers synchronously; a black frame would tear down its visual producer.
        if case .composition = next {
            return false
        }
        if next.hasVisual {
            return false
        }
        return AudienceArtModel.needsBlackout(from: previous, to: next)
    }

    private static func dominantLayer(in track: PublicTrack?, previous deck: Int?) -> PublicTrack? {
        guard let track else { return nil }
        var strongest = track.opacity > 0 ? track : nil
        var incumbent = deck != nil && track.deck == deck ? strongest : nil
        for layer in track.companions where layer.opacity > 0 {
            if let deck, layer.deck == deck {
                incumbent = layer
            }
            if let best = strongest {
                let winsTie = layer.opacity == best.opacity && (layer.deck ?? Int.max) < (best.deck ?? Int.max)
                if layer.opacity > best.opacity || winsTie {
                    strongest = layer
                }
            } else {
                strongest = layer
            }
        }
        guard var winner = strongest else { return nil }
        // Five percentage points of headroom prevents small fader fluctuations from flipping decks.
        if let incumbent, winner.opacity <= incumbent.opacity + 0.05 {
            winner = incumbent
        }
        winner.companions.removeAll()
        return winner
    }
}
