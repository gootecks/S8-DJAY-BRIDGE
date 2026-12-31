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

    func audiencePresentation(_ base: PublicScene, dominantDeck: inout Int?) -> PublicScene {
        guard case let .nowPlaying(track) = base else {
            dominantDeck = nil
            return base
        }
        guard let track else {
            dominantDeck = nil
            if visualBackdrop {
                return .visual
            }
            return showsArtwork ? .nowPlaying(nil) : .blackout
        }
        if layout == .fixed, showsArtwork, showsTitle, showsArtist, !visualBackdrop {
            dominantDeck = nil
            return base
        }
        var filtered = track.filtered(artwork: showsArtwork, title: showsTitle, artist: showsArtist)
        if layout == .dominant {
            filtered = Self.dominantLayer(in: filtered, previous: dominantDeck)
        }
        dominantDeck = layout == .dominant ? filtered?.deck : nil
        guard let filtered else { return visualBackdrop ? .visual : .blackout }
        return .composition(AudienceComposition(visual: visualBackdrop, track: filtered, layout: layout))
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
