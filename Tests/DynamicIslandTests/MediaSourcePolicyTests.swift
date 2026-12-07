import Testing
@testable import DynamicIsland

struct MediaSourcePolicyTests {
    @Test func freshDesktopPlaybackCanFillAnEmptySystemState() {
        var policy = MediaSourcePolicy()
        policy.systemDidUpdate()
        #expect(policy.choice(systemAvailable: true, hasSystemTrack: false) == .none)

        policy.directDidUpdate(bundleID: "com.spotify.client", playing: true, hasTitle: true)
        #expect(policy.choice(systemAvailable: true, hasSystemTrack: false) == .direct)
        #expect(policy.isFreshPlayingPlayer("com.spotify.client"))
        #expect(!policy.isFreshPlayingPlayer("com.apple.Music"))
    }

    @Test func aNewSystemUpdateInvalidatesOlderDesktopPlayback() {
        var policy = MediaSourcePolicy()
        policy.directDidUpdate(bundleID: "com.apple.Music", playing: true, hasTitle: true)
        #expect(policy.choice(systemAvailable: true, hasSystemTrack: false) == .direct)

        policy.systemDidUpdate()
        #expect(policy.choice(systemAvailable: true, hasSystemTrack: false) == .none)
        #expect(!policy.isFreshPlayingPlayer("com.apple.Music"))
    }

    @Test func aRealSystemTrackKeepsPriorityOverDesktopNotifications() {
        var policy = MediaSourcePolicy()
        policy.directDidUpdate(bundleID: "com.spotify.client", playing: true, hasTitle: true)
        #expect(policy.choice(systemAvailable: true, hasSystemTrack: true) == .system)
    }

    @Test func aPausedOrEmptyDesktopNotificationCannotRestorePlayback() {
        var policy = MediaSourcePolicy()
        policy.directDidUpdate(bundleID: "com.apple.Music", playing: true, hasTitle: true)
        policy.directDidUpdate(bundleID: "com.apple.Music", playing: false, hasTitle: true)
        #expect(policy.choice(systemAvailable: true, hasSystemTrack: false) == .none)

        policy.directDidUpdate(bundleID: "com.apple.Music", playing: true, hasTitle: false)
        #expect(policy.choice(systemAvailable: true, hasSystemTrack: false) == .none)
    }

    @Test func anUnavailableSystemAdapterAllowsOrdinaryDirectFallback() {
        var policy = MediaSourcePolicy()
        policy.systemDidUpdate()
        #expect(policy.choice(systemAvailable: false, hasSystemTrack: false) == .direct)
    }
}
