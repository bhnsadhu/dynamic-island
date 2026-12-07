import Foundation

/// Stores file references only. Removing a reference never touches its file.
public struct ShelfCollection: Equatable, Sendable {
    public static let capacity = 12
    public private(set) var urls: [URL] = []

    public init() {}

    public struct AddResult: Equatable, Sendable {
        public var added = 0
        public var missing = 0
        public var unsupported = 0
        public var overflow = 0
    }

    @discardableResult
    public mutating func add(_ candidates: [URL], exists: (URL) -> Bool) -> AddResult {
        var result = AddResult()
        for candidate in candidates {
            guard candidate.isFileURL else {
                result.unsupported += 1
                continue
            }
            let url = candidate.standardizedFileURL.resolvingSymlinksInPath()
            guard !urls.contains(url) else { continue }
            guard exists(url) else {
                result.missing += 1
                continue
            }
            guard urls.count < Self.capacity else {
                result.overflow += 1
                continue
            }
            urls.append(url)
            result.added += 1
        }
        return result
    }

    public mutating func remove(_ url: URL) {
        urls.removeAll { $0 == url }
    }

    public mutating func clear() {
        urls.removeAll()
    }
}
