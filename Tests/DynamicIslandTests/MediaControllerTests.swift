import Foundation
import Testing
@testable import DynamicIsland

@MainActor
struct MediaControllerTests {
    @Test func automaticMusicDefaultsOnAndExplicitOptOutSurvivesRelaunch() throws {
        let name = "DynamicIsland.MediaTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let controller = MediaController(defaults: defaults)
        defer { controller.stop() }
        #expect(controller.enabled)

        controller.disable()
        let relaunched = MediaController(defaults: defaults)
        defer { relaunched.stop() }
        #expect(!relaunched.enabled)
        #expect(!relaunched.isBusy)
        #expect(!relaunched.hasTrack)
        #expect(!relaunched.canControl)
    }

    @Test func stoppingObserversDoesNotTurnOffAutomaticMusicForNextLaunch() throws {
        let name = "DynamicIsland.MediaTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: "musicIntegrationEnabled")
        let controller = MediaController(defaults: defaults)
        controller.stop()

        #expect(defaults.bool(forKey: "musicIntegrationEnabled"))
        let relaunched = MediaController(defaults: defaults)
        defer { relaunched.stop() }
        #expect(relaunched.enabled)
    }
}
