import Foundation
import Testing
@testable import DynamicIsland

@MainActor
struct IslandVisibilityTests {
    @Test func turningOffClearsExpandedAndTransientPresentation() throws {
        try withIsolatedModel { model, _ in
            model.expand()
            model.isPinned = true
            model.showToast(IslandToast(title: "Volume", subtitle: "50%", symbol: "speaker.wave.2.fill"))
            #expect(model.isExpanded)
            #expect(model.toast != nil)

            model.setEnabled(false)

            #expect(!model.isEnabled)
            #expect(!model.isPresented)
            #expect(!model.preferences.islandEnabled)
            #expect(!model.isExpanded)
            #expect(!model.isPinned)
            #expect(model.toast == nil)
        }
    }

    @Test func disabledIslandRejectsExpansionAndActivityAlerts() throws {
        try withIsolatedModel { model, _ in
            var focusRequests = 0
            model.onExpand = { focusRequests += 1 }
            model.setEnabled(false)

            model.expand()
            model.expand(takeFocus: true)
            model.toggleExpanded()
            model.showToast(IslandToast(title: "Power connected", subtitle: "Charging", symbol: "bolt.fill"))

            #expect(!model.isExpanded)
            #expect(!model.isPresented)
            #expect(model.toast == nil)
            #expect(focusRequests == 0)
        }
    }

    @Test func timerActivityPresentsTheIslandAndResetRestoresIdleState() throws {
        try withIsolatedModel { model, _ in
            // Hardware may report an existing microphone stream in the test host.
            // Keep that real ambient state rather than requiring a silent Mac.
            let idlePresentation = model.isPresented
            #expect(!model.isExpanded)
            #expect(model.toast == nil)
            #expect(idlePresentation == model.audio.isMicrophoneInUse)

            model.timer.start(minutes: 1)
            #expect(model.isPresented)
            #expect(!model.isExpanded)
            model.timer.pause()
            #expect(model.isPresented)

            model.setEnabled(false)
            #expect(model.timer.isActive)
            #expect(!model.isPresented)
            model.setEnabled(true)
            #expect(model.isPresented)

            model.timer.reset()
            #expect(model.isPresented == idlePresentation)
            model.expand()
            #expect(model.isPresented)
            model.collapse()
            #expect(model.isPresented == idlePresentation)
        }
    }

    @Test func disabledPreferenceSurvivesReload() throws {
        try withIsolatedModel { model, defaults in
            #expect(model.isEnabled)
            model.setEnabled(false)

            let reloaded = Preferences(defaults: defaults)
            #expect(!reloaded.islandEnabled)
        }
    }

    @Test func reEnablingRestoresExpansionAndNotifiesOnlyForChanges() throws {
        try withIsolatedModel { model, _ in
            var visibilityChanges: [Bool] = []
            var focusRequests = 0
            model.onVisibilityChange = { visibilityChanges.append(model.isEnabled) }
            model.onExpand = { focusRequests += 1 }

            model.setEnabled(true)
            model.setEnabled(false)
            model.setEnabled(false)
            model.toggleEnabled()
            model.setEnabled(true)
            model.expand(takeFocus: true)

            #expect(visibilityChanges == [false, true])
            #expect(model.isEnabled)
            #expect(model.isExpanded)
            #expect(focusRequests == 1)
        }
    }

    @Test func turningOffCancelsPendingHoverAndReEnablingAcceptsNewHover() async throws {
        let suiteName = "DynamicIslandTests.Visibility.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let model = IslandModel(preferences: Preferences(defaults: defaults))
        defer {
            stop(model)
            defaults.removePersistentDomain(forName: suiteName)
        }

        model.setHover(true)
        model.setEnabled(false)
        try await Task.sleep(for: .milliseconds(300))

        #expect(!model.isExpanded)
        #expect(!model.isEnabled)

        model.setEnabled(true)
        model.setHover(true)
        try await Task.sleep(for: .milliseconds(300))
        #expect(model.isExpanded)
    }

    private func withIsolatedModel(_ body: (IslandModel, UserDefaults) throws -> Void) throws {
        let suiteName = "DynamicIslandTests.Visibility.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let model = IslandModel(preferences: Preferences(defaults: defaults))
        defer {
            stop(model)
            defaults.removePersistentDomain(forName: suiteName)
        }
        try body(model, defaults)
    }

    private func stop(_ model: IslandModel) {
        model.onVisibilityChange = nil
        model.onExpand = nil
        model.collapse()
        model.timer.reset()
        model.audio.stop()
        model.media.stop()
    }
}
