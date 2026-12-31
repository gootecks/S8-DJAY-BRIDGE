import S8Views

extension AudienceManager {
    /// The operator page shows the selected mode, even when the public canvas is cut to black.
    func panelStatus(overrides: RigAudienceStatus.Overrides) -> RigAudienceStatus {
        let destination: String = if isPreview {
            "Mac Preview"
        } else if let display {
            output.destinations.first { $0.id == display }?.name ?? "Unavailable display"
        } else {
            "No display selected"
        }
        let scene = switch mode {
        case .visual: "Visual"
        case .countdown: "Countdown"
        case .nowPlaying: "Now Playing"
        case .blackout: "Black"
        }
        return RigAudienceStatus(
            destination: destination, armed: armed, cut: cutActive, locked: locked,
            scene: scene, guidance: panelGuidance(overrides: overrides), overrides: overrides
        )
    }

    private func panelGuidance(overrides: RigAudienceStatus.Overrides) -> String {
        if armed {
            return armedPanelGuidance(overrides: overrides)
        }
        if let armBlocker {
            return "On Mac: \(armBlocker)"
        }
        if status.hasPrefix("Output did not open:") {
            return "Output failed; check Displays on Mac"
        }
        return overrides.contains(.arm) ? "Arm in black on Mac" : "Press 2 to arm in black"
    }

    private func armedPanelGuidance(overrides: RigAudienceStatus.Overrides) -> String {
        if cutActive {
            return overrides.contains(.cut) ? "Resume on Mac" : "Press 3 to resume the selected scene"
        }
        if isPreview {
            return overrides.contains(.arm) ? "Preview only; close on Mac" : "Preview only; press 2 to close"
        }
        if mode == .blackout {
            if overrides.contains(.scenes) {
                return "Select a scene on Mac"
            }
            if !overrides.isDisjoint(with: .scenes) {
                return "Turn a scene encoder"
            }
            return "Turn E1-E3 to select a scene"
        }
        return switch (overrides.contains(.cut), overrides.contains(.arm)) {
        case (true, true): "Cut or stop on Mac"
        case (true, false): "Cut on Mac or press 2 to stop"
        case (false, true): "Press 3 to cut or stop on Mac"
        case (false, false): "Press 3 to cut or 2 to stop"
        }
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
        guard let selected = Self.audienceMode(for: encoder) else { return }
        if clockwise, mode != selected {
            selectMode(selected)
        } else if !clockwise, mode == selected {
            selectMode(.blackout)
        }
    }

    private static func audienceMode(for encoder: Int) -> AudienceMode? {
        switch encoder {
        case 1: .visual
        case 2: .countdown
        case 3: .nowPlaying
        default: nil
        }
    }
}
