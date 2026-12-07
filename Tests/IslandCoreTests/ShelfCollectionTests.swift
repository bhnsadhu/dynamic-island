import Foundation
import Testing
@testable import IslandCore

struct ShelfCollectionTests {
    @Test func rejectsRemoteAndMissingFilesWithoutDiscardingValidFiles() {
        var shelf = ShelfCollection()
        let valid = URL(fileURLWithPath: "/tmp/shelf-valid.txt").resolvingSymlinksInPath()
        let missing = URL(fileURLWithPath: "/tmp/shelf-missing.txt")
        let remote = URL(string: "https://example.com/file.txt")!
        let result = shelf.add([remote, missing, valid]) { $0 == valid }
        #expect(result.added == 1)
        #expect(result.missing == 1)
        #expect(result.unsupported == 1)
        #expect(shelf.urls == [valid])
    }

    @Test func standardizesAndDeduplicatesFiles() {
        var shelf = ShelfCollection()
        let first = URL(fileURLWithPath: "/tmp/folder/../shelf.txt")
        let second = URL(fileURLWithPath: "/tmp/shelf.txt")
        let result = shelf.add([first, second]) { _ in true }
        #expect(result.added == 1)
        #expect(shelf.urls.count == 1)
    }

    @Test func capacityIsEnforcedAndRemovingMakesRoom() {
        var shelf = ShelfCollection()
        let urls = (0..<15).map { URL(fileURLWithPath: "/tmp/shelf-\($0)") }
        let result = shelf.add(urls) { _ in true }
        #expect(result.added == 12)
        #expect(result.overflow == 3)
        #expect(shelf.urls.count == ShelfCollection.capacity)
        shelf.remove(urls[0].standardizedFileURL.resolvingSymlinksInPath())
        let added = shelf.add([urls[14]]) { _ in true }
        #expect(added.added == 1)
        #expect(shelf.urls.count == ShelfCollection.capacity)
        shelf.clear()
        #expect(shelf.urls.isEmpty)
    }
}
