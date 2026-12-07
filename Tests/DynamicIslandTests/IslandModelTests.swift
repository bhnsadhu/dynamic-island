import Testing
@testable import DynamicIsland

@MainActor
struct IslandModelTests {
    @Test func passiveExpansionDoesNotRequestKeyboardFocus() {
        let model = IslandModel()
        defer { stop(model) }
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

    @Test func repeatedPassiveAlertsReturnToCollapsedState() async throws {
        let model = IslandModel()
        defer { stop(model) }
        // Tests use the test host's defaults and never write app preferences.
        try #require(model.preferences.showActivityAlerts)
        var focusRequests = 0
        model.onExpand = { focusRequests += 1 }
        let first = IslandToast(title: "Volume", subtitle: "50%", symbol: "speaker.wave.2.fill")
        let second = IslandToast(title: "Power connected", subtitle: "Charging", symbol: "bolt.fill")

        model.showToast(first)
        #expect(model.isExpanded)
        try await Task.sleep(for: .milliseconds(100))
        model.showToast(second)
        #expect(model.toast == second)
        #expect(focusRequests == 0)

        try await Task.sleep(for: .milliseconds(3_300))
        #expect(model.toast == nil)
        #expect(!model.isExpanded)
        #expect(focusRequests == 0)
    }

    private func stop(_ model: IslandModel) {
        model.collapse()
        model.timer.reset()
        model.audio.stop()
        model.media.stop()
    }
}
