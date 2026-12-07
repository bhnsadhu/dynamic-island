import Foundation
import Testing
@testable import DynamicIsland

struct SystemMediaSnapshotTests {
    @Test func browserSnapshotUsesParentApplicationAndEnabledControls() throws {
        let snapshot = try #require(try SystemMediaSnapshot.decode(Data(#"{"type":"data","diff":false,"payload":{"title":"Example video","artist":"Example channel","bundleIdentifier":"com.apple.WebKit.GPU","parentApplicationBundleIdentifier":"com.apple.Safari","playing":true,"supportedCommands":[{"id":2,"enabled":true},{"id":4,"enabled":false}]}}"#.utf8)))
        #expect(snapshot.title == "Example video")
        #expect(snapshot.artist == "Example channel")
        #expect(snapshot.bundleIdentifier == "com.apple.Safari")
        #expect(snapshot.playing)
        #expect(snapshot.supports(2))
        #expect(!snapshot.supports(4))
        #expect(!snapshot.supports(5))
    }

    @Test func emptyStateClearsEndedPlayback() throws {
        let snapshot = try SystemMediaSnapshot.decode(Data(#"{"type":"data","diff":false,"payload":{}}"#.utf8))
        #expect(snapshot == nil)
    }

    @Test func pausedTrackRetainsMetadataWithoutReportingPlayback() throws {
        let snapshot = try #require(try SystemMediaSnapshot.decode(Data(#"{"type":"data","diff":false,"payload":{"title":"Paused track","bundleIdentifier":"com.google.Chrome","playing":false}}"#.utf8)))
        #expect(snapshot.title == "Paused track")
        #expect(!snapshot.playing)
        #expect(snapshot.artist.isEmpty)
    }

    @Test func rejectsMalformedOrPartialEvents() {
        #expect(throws: (any Error).self) {
            try SystemMediaSnapshot.decode(Data("not json".utf8))
        }
        #expect(throws: SystemMediaSnapshot.DecodeError.self) {
            try SystemMediaSnapshot.decode(Data(#"{"type":"data","diff":true,"payload":{"playing":false}}"#.utf8))
        }
        #expect(throws: SystemMediaSnapshot.DecodeError.self) {
            try SystemMediaSnapshot.decode(Data(repeating: 0, count: SystemMediaSnapshot.maximumFrameBytes + 1))
        }
    }

    @Test func oversizedArtworkDoesNotDiscardTheTrack() throws {
        let large = Data(repeating: 1, count: SystemMediaSnapshot.maximumArtworkBytes + 1).base64EncodedString()
        let event: [String: Any] = ["type": "data", "diff": false, "payload": [
            "title": "Track", "bundleIdentifier": "com.spotify.client", "playing": true, "artworkData": large
        ]]
        let snapshot = try #require(try SystemMediaSnapshot.decode(JSONSerialization.data(withJSONObject: event)))
        #expect(snapshot.title == "Track")
        #expect(snapshot.artworkData == nil)
    }

    @Test func optionalArtworkAndUnknownCommandListRemainUsable() throws {
        let data = Data([0, 1, 2, 3])
        let event: [String: Any] = ["type": "data", "diff": false, "payload": [
            "title": "Track", "bundleIdentifier": "com.spotify.client", "playing": true, "artworkData": data.base64EncodedString()
        ]]
        let snapshot = try #require(try SystemMediaSnapshot.decode(JSONSerialization.data(withJSONObject: event)))
        #expect(snapshot.artworkData == data)
        #expect(snapshot.enabledCommands == nil)
        #expect(snapshot.supports(2))
    }
}
