import Foundation
import Testing
@testable import DynamicIsland

@MainActor
struct IslandModelTests {
    @Test func passiveExpansionDoesNotRequestKeyboardFocus() throws {
        let suiteName = "DynamicIslandTests.Focus.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let model = IslandModel(preferences: Preferences(defaults: defaults))
        defer {
            stop(model)
            defaults.removePersistentDomain(forName: suiteName)
        }
        var focusRequests = 0
        model.onExpand = { focusRequests += 1 }

        model.expand()
        #expect(model.isExpanded)
        #expect(focusRequests == 0)

        model.collapse()
        model.expand(takeFocus: true)
        #expect(model.isExpanded)
        #expect(focusRequests == 1)
    }

    @Test func repeatedPassiveAlertsExpireWithoutExpandingOrTakingFocus() async throws {
        let suiteName = "DynamicIslandTests.Alerts.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let model = IslandModel(preferences: Preferences(defaults: defaults))
        defer {
            stop(model)
            defaults.removePersistentDomain(forName: suiteName)
        }
        var focusRequests = 0
        model.onExpand = { focusRequests += 1 }
        let first = IslandToast(title: "Volume", subtitle: "50%", symbol: "speaker.wave.2.fill")
        let second = IslandToast(title: "Power connected", subtitle: "Charging", symbol: "bolt.fill")

        model.showToast(first)
        #expect(!model.isExpanded)
        #expect(model.isPresented)
        try await Task.sleep(for: .milliseconds(100))
        model.showToast(second)
        #expect(model.toast == second)
        #expect(focusRequests == 0)

        try await Task.sleep(for: .milliseconds(3_300))
        #expect(model.toast == nil)
        #expect(!model.isExpanded)
        #expect(model.isPresented == model.hasActivity)
        #expect(focusRequests == 0)
    }

    @Test(arguments: [false, true])
    func leavingDuringAlertCollapsesOnlyUnpinnedIsland(pinned: Bool) async throws {
        let suiteName = "DynamicIslandTests.AlertDismissal.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let model = IslandModel(preferences: Preferences(defaults: defaults))
        defer {
            stop(model)
            defaults.removePersistentDomain(forName: suiteName)
        }

        model.setHover(true)
        model.expand()
        model.isPinned = pinned
        model.showToast(IslandToast(title: "Power connected", subtitle: "Charging", symbol: "bolt.fill"))
        model.setHover(false)
        #expect(model.isExpanded)

        try await Task.sleep(for: .milliseconds(3_300))

        #expect(model.toast == nil)
        #expect(model.isExpanded == pinned)
    }

    private func stop(_ model: IslandModel) {
        model.collapse()
        model.timer.reset()
        model.audio.stop()
        model.media.stop()
    }
}
