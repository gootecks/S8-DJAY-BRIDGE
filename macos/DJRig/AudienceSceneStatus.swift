/// Status of the presented scene, distinct from which layers are enabled.
enum AudienceSceneStatus {
    @MainActor
    static func label(for manager: AudienceManager, includesLayout: Bool = false) -> String {
        if manager.cutActive {
            return "Blackout active"
        }
        return switch manager.scene {
        case .blackout:
            manager.layers.isEmpty ? "Showing black · No layers on" : "Showing black · Enabled layers not visible"
        case .visual:
            "Showing Visual"
        case let .nowPlaying(track):
            track == nil ? "Generated art · No track visible" : "Showing Now Playing"
        case .countdown:
            "Showing countdown"
        case .celebration:
            "Showing celebration"
        case let .composition(composition):
            compositionLabel(composition, includesLayout: includesLayout)
        }
    }

    @MainActor
    static func layerLabel(_ layer: AudienceLayers, for manager: AudienceManager) -> String {
        guard manager.layers.contains(layer) else { return "Off" }
        if layer == .nowPlaying, manager.scene == .nowPlaying(nil) {
            return "On · Generated art"
        }
        return manager.visibleLayers.contains(layer) ? "On · Visible" : "On · Not visible"
    }

    /// Describe approved field types without exposing their values in operator captures.
    static func visibleTrackFields(in scene: PublicScene) -> String? {
        guard let track = scene.publicTrack else { return nil }
        let companions = track.companions.lazy.filter { $0.opacity > 0 }
        let primaryIsVisible = track.opacity > 0
        var fields = ""
        if (primaryIsVisible && track.artwork != nil) || companions.contains(where: { $0.artwork != nil }) {
            fields = "artwork"
        } else if case .nowPlaying = scene {
            fields = "generated artwork"
        }
        if (primaryIsVisible && !track.title.isEmpty) || companions.contains(where: { !$0.title.isEmpty }) {
            fields += fields.isEmpty ? "title" : ", title"
        }
        if (primaryIsVisible && !track.artist.isEmpty) || companions.contains(where: { !$0.artist.isEmpty }) {
            fields += fields.isEmpty ? "artist" : ", artist"
        }
        return fields.isEmpty ? nil : fields
    }

    private static func compositionLabel(_ composition: AudienceComposition, includesLayout: Bool) -> String {
        var content = composition.visual ? "Visual" : ""
        if composition.celebrating {
            content += content.isEmpty ? "celebration" : " + celebration"
        } else {
            if composition.countdown != nil {
                content += content.isEmpty ? "countdown" : " + countdown"
            }
            if composition.track != nil {
                content += content.isEmpty ? "Now Playing" : " + Now Playing"
                if includesLayout {
                    content += " · \(composition.layout.label)"
                }
            }
        }
        return content.isEmpty ? "Showing black" : "Showing \(content)"
    }
}
