import AppKit
import IslandCore
import Observation

struct ShelfItem: Identifiable {
    let url: URL
    var id: URL { url }
    var name: String { url.lastPathComponent }
    var icon: NSImage { NSWorkspace.shared.icon(forFile: url.path) }
}

@MainActor
@Observable
final class FileShelf {
    private var collection = ShelfCollection()
    var error: String?

    var items: [ShelfItem] { collection.urls.map { ShelfItem(url: $0) } }

    @discardableResult
    func add(urls: [URL]) -> Int {
        let result = collection.add(urls) {
            FileManager.default.fileExists(atPath: $0.path)
        }
        var messages: [String] = []
        if result.overflow > 0 { messages.append("The shelf holds up to 12 files. Remove one to add another.") }
        if result.missing > 0 { messages.append("Some files could not be found.") }
        if result.unsupported > 0 { messages.append("Drop files or folders from Finder.") }
        error = messages.isEmpty ? nil : messages.joined(separator: " ")
        return result.added
    }

    func remove(id: URL) {
        collection.remove(id)
        error = nil
    }

    func clear() {
        collection.clear()
        error = nil
    }

    func open(_ item: ShelfItem) {
        guard FileManager.default.fileExists(atPath: item.url.path) else {
            error = "This file has moved or was deleted. Remove it and add it again."
            return
        }
        if !NSWorkspace.shared.open(item.url) {
            error = "This file could not be opened. Try Show in Finder."
        } else {
            error = nil
        }
    }

    func reveal(_ item: ShelfItem) {
        guard FileManager.default.fileExists(atPath: item.url.path) else {
            error = "This file has moved or was deleted. Remove it and add it again."
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
        error = nil
    }
}
