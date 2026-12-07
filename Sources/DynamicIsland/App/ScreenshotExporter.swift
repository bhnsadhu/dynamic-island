import AppKit
import SwiftUI

/// A launch-only development utility for compact and timer layout captures.
enum ScreenshotExporter {
    static func export(model: IslandModel, to directory: URL) throws {
        model.audio.stop()
        model.media.stop()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let originalTab = model.selectedTab
        let originalExpanded = model.isExpanded
        let originalPinned = model.isPinned
        let originalMinutes = model.timer.selectedMinutes
        let startedTimer = !model.timer.isActive && !model.timer.isComplete
        defer {
            model.selectedTab = originalTab
            model.isExpanded = originalExpanded
            model.isPinned = originalPinned
            if startedTimer {
                model.timer.reset()
                model.timer.selectedMinutes = originalMinutes
            }
        }

        model.isPinned = true
        model.isExpanded = false
        try render(model: model, to: directory.appendingPathComponent("compact.png"))
        if startedTimer {
            model.selectedTab = .timer
            model.isExpanded = true
            try render(model: model, to: directory.appendingPathComponent("timer-setup.png"))
            model.isExpanded = false
            model.timer.start(minutes: 25)
        }
        try render(model: model, to: directory.appendingPathComponent("compact-active.png"))
        model.isExpanded = true
        model.selectedTab = .timer
        try render(model: model, to: directory.appendingPathComponent("timer.png"))
    }

    private static func render(model: IslandModel, to url: URL) throws {
        let width: CGFloat = model.isExpanded ? 480 : model.compactWidth + 40
        let height: CGFloat = model.isExpanded ? 350 : model.compactHeight + 20
        let content = IslandView(model: model)
            .frame(width: width, height: height)
            .transaction { transaction in
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
        let bounds = NSRect(x: 0, y: 0, width: width, height: height)
        let host = NSHostingView(rootView: content)
        host.frame = bounds
        host.wantsLayer = true
        let window = NSWindow(contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = host
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: bounds) else {
            throw CocoaError(.fileWriteUnknown)
        }
        host.cacheDisplay(in: bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try data.write(to: url, options: .atomic)
        window.close()
    }
}
