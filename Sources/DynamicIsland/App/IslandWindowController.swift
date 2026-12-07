import AppKit
import SwiftUI
import IslandCore

final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class IslandWindowController {
    let model: IslandModel
    private(set) var panel: IslandPanel
    private var geometry: IslandGeometry?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var screenObserver: NSObjectProtocol?
    private let hostingSize = CGSize(width: 500, height: 380)
    private let expandedSize = CGSize(width: 440, height: 330)
    var isVisible = true

    init(model: IslandModel) {
        self.model = model
        panel = IslandPanel(contentRect: .zero,
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.animationBehavior = .none
        panel.title = "Dynamic Island"
        panel.contentView = NSHostingView(rootView:
            IslandView(model: model)
                .frame(width: hostingSize.width, height: hostingSize.height, alignment: .top)
        )
        model.onLayoutChange = { [weak self] in
            guard let self else { return }
            if !model.isExpanded { panel.resignKey() }
            updateMouseInteraction()
        }
        model.onExpand = { [weak self] in self?.panel.makeKey() }
        model.preferences.onDisplayChange = { [weak self] in self?.position() }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.position() }
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .leftMouseDown]) { [weak self] event in
            MainActor.assumeIsolated {
                self?.handlePointer(event)
            }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .leftMouseDown, .keyDown]) { [weak self] event in
            let handled = MainActor.assumeIsolated {
                guard let self else { return false }
                if event.type == .keyDown, event.keyCode == 53, self.panel.isKeyWindow {
                    self.model.collapse()
                    return true
                }
                if event.type == .keyDown, event.modifierFlags.contains(.command), event.characters == "," {
                    self.model.openSettings?()
                    return true
                }
                if event.type != .keyDown { self.handlePointer(event) }
                return false
            }
            return handled ? nil : event
        }
        position()
    }

    func position() {
        let selected = NSScreen.screens.first { Self.identifier($0) == model.preferences.displayID }
        let screen = selected ?? NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return }
        let layout = IslandGeometry(screen: screen.frame, safeAreaTop: screen.safeAreaInsets.top,
                                    leftArea: screen.auxiliaryTopLeftArea, rightArea: screen.auxiliaryTopRightArea)
        geometry = layout
        model.notchWidth = layout.notchWidth
        model.topInset = layout.topInset
        model.compactWidth = layout.compactSize.width
        model.compactHeight = layout.compactSize.height
        panel.setFrame(layout.frame(size: hostingSize), display: true)
        updateMouseInteraction()
        if isVisible { panel.orderFrontRegardless() }
    }

    func toggleVisibility() {
        isVisible.toggle()
        if isVisible { position() } else { model.collapse(); panel.orderOut(nil) }
    }

    func show() {
        isVisible = true
        position()
        model.expand(takeFocus: true)
    }

    private func handlePointer(_ event: NSEvent) {
        guard isVisible else { return }
        updateMouseInteraction()
        if event.type == .leftMouseDown, panel.ignoresMouseEvents, !model.isPinned {
            model.collapse()
        }
    }

    private func updateMouseInteraction() {
        guard let geometry else { return }
        let inside = geometry.contains(NSEvent.mouseLocation, expanded: model.isExpanded, expandedSize: expandedSize)
        panel.ignoresMouseEvents = !inside
        model.setHover(inside)
    }

    static func identifier(_ screen: NSScreen) -> String {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.stringValue ?? screen.localizedName
    }

    func stop() {
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        panel.orderOut(nil)
    }
}
