import S8Views

extension AudienceManager {
    /// Enabled layers stay listed on the private page even during a blackout.
    func panelStatus(overrides: RigAudienceStatus.Overrides) -> RigAudienceStatus {
        let destination: String = if isPreview {
            "Mac Preview"
        } else if let display {
            output.destinations.first { $0.id == display }?.name ?? "Unavailable display"
        } else {
            "No display selected"
        }
        let visible = visibleLayers
        func state(of layer: AudienceLayers) -> RigAudienceStatus.LayerState {
            guard layers.contains(layer) else { return .off }
            return visible.contains(layer) ? .visible : .hidden
        }
        return RigAudienceStatus(
            destination: destination, armed: armed, cut: cutActive, locked: locked,
            visual: state(of: .visual), countdown: state(of: .countdown), nowPlaying: state(of: .nowPlaying),
            guidance: panelGuidance(visible: visible, overrides: overrides), overrides: overrides
        )
    }

    private func panelGuidance(visible: AudienceLayers, overrides: RigAudienceStatus.Overrides) -> String {
        if armed {
            return armedPanelGuidance(visible: visible, overrides: overrides)
        }
        if let armBlocker {
            return "On Mac: \(armBlocker)"
        }
        if openFailed {
            return "Output failed; check Displays on Mac"
        }
        return overrides.contains(.arm) ? "Arm in black on Mac" : "Press 2 to arm in black"
    }

    private func armedPanelGuidance(visible: AudienceLayers, overrides: RigAudienceStatus.Overrides) -> String {
        if cutActive {
            return overrides.contains(.cut) ? "Blackout active. Resume on Mac." : "Blackout active. Press 3 to resume."
        }
        let hidden = layers.subtracting(visible)
        if !hidden.isEmpty {
            return panelHiddenReasons(hidden)
        }
        if isPreview {
            return overrides.contains(.arm) ? "Preview only; close on Mac" : "Preview only; press 2 to close"
        }
        if layers.isEmpty {
            return overrides.isSuperset(of: .encoders) ? "All layers off. Turn on layers on Mac." : "All layers off."
        }
        return "Enabled layers visible"
    }

    private func panelHiddenReasons(_ hidden: AudienceLayers) -> String {
        var reasons: [String] = []
        if hidden.contains(.visual) {
            reasons.append("Visual unavailable")
        }
        if hidden.contains(.countdown) {
            reasons.append(panelCountdownReason)
        }
        if hidden.contains(.nowPlaying) {
            reasons.append(panelNowPlayingReason)
        }
        return reasons.joined(separator: " · ")
    }

    private var panelCountdownReason: String {
        guard let remainingSeconds else { return "No countdown target" }
        if Double(remainingSeconds) > AudienceClock.maximumCountdownSeconds {
            return "Countdown not due"
        }
        return remainingSeconds == 0 ? "Countdown ended" : "Countdown not active"
    }

    private var panelNowPlayingReason: String {
        let celebrating = switch scene {
        case .celebration: true
        case let .composition(composition): composition.celebrating
        default: false
        }
        if celebrating {
            return "Celebration takes priority"
        }
        let textEnabled = showsTitle || showsArtist
        if !showsArtwork, !textEnabled {
            return "Deck fields disabled"
        }
        let generated = scene == .nowPlaying(nil)
        let source = generated ? "Generated artwork" : "No eligible deck data"
        if !shareTrack, textEnabled {
            return showsArtwork ? "\(source) · Text sharing off" : "Artwork off · Text sharing off"
        }
        return generated ? "\(source) · No eligible deck data" : source
    }

    /// Called only for buttons not taken by an assignment or Learn, on the initiating panel's Audience page.
    func handleAudienceButton(_ slot: Int, down: Bool) -> Bool {
        switch slot {
        case 2:
            guard down else { return true }
            if armed {
                disarm()
            } else {
                armDisplay()
            }
        case 3:
            guard down, armed else { return true }
            if cutActive {
                resume()
            } else {
                cutToBlack()
            }
        default:
            return false
        }
        return true
    }

    /// Called after raw encoder counts cross the deliberate-turn threshold.
    func handleAudienceTurn(_ encoder: Int, clockwise: Bool) {
        let layer: AudienceLayers
        switch encoder {
        case 1: layer = .visual
        case 2: layer = .countdown
        case 3: layer = .nowPlaying
        default: return
        }
        setLayer(layer, enabled: clockwise)
    }
}
