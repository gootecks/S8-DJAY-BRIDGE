/// Status of the presented scene, not just the selected mode or the enabled backdrop.
enum AudienceSceneStatus {
    @MainActor
    static func label(for manager: AudienceManager, includesLayout: Bool = false) -> String {
        if manager.cutActive {
            return "Blackout active"
        }
        return switch manager.scene {
        case .blackout:
            manager.mode == .nowPlaying ? "Black · no Now Playing content" : "Showing black"
        case .visual:
            manager.mode == .nowPlaying ? "Visual · no Now Playing content" : "Showing Visual scene"
        case let .nowPlaying(track):
            track == nil ? "Now Playing · generated artwork only" : "Showing Now Playing"
        case .countdown:
            "Showing countdown"
        case .celebration:
            "Showing celebration"
        case let .composition(composition):
            compositionLabel(composition, includesLayout: includesLayout)
        }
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
        guard composition.track != nil else {
            return composition.visual ? "Visual · no Now Playing content" : "Black · no Now Playing content"
        }
        let content = composition.visual ? "Now Playing over Visual" : "Showing Now Playing"
        return includesLayout ? "\(content) · \(composition.layout.label)" : content
    }
}
