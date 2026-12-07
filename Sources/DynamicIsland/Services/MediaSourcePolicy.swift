/// Desktop notifications may fill an empty system state, but only if they
/// arrived after its latest update. Older cached playback must stay cleared.
nonisolated struct MediaSourcePolicy {
    enum Choice: Equatable { case system, direct, none }
    private var freshPlayingPlayers: Set<String> = []

    mutating func systemDidUpdate() {
        freshPlayingPlayers.removeAll()
    }

    mutating func directDidUpdate(bundleID: String, playing: Bool, hasTitle: Bool) {
        if playing && hasTitle { freshPlayingPlayers.insert(bundleID) }
        else { freshPlayingPlayers.remove(bundleID) }
    }

    func isFreshPlayingPlayer(_ bundleID: String) -> Bool {
        freshPlayingPlayers.contains(bundleID)
    }

    func choice(systemAvailable: Bool, hasSystemTrack: Bool) -> Choice {
        guard systemAvailable else { return .direct }
        if hasSystemTrack { return .system }
        return freshPlayingPlayers.isEmpty ? .none : .direct
    }
}
