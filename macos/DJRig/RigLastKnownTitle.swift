extension HubFrame.Deck {
    /// Historical display text only, never a substitute for the current frame's evidence.
    func lastKnownPausedTitle(previous: String?, fresh: Bool, invalidated: Bool) -> String? {
        guard !invalidated, loaded != false, state != .playing else { return nil }
        return state == .paused && fresh ? displayTitle : previous
    }
}
