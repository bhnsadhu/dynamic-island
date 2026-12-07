import AppKit
import Observation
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
    var isVisible: Bool { model.isEnabled }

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
        model.onVisibilityChange = { [weak self] in self?.applyVisibility() }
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
        observePresentation()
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
        model.toggleEnabled()
    }

    private func applyVisibility() {
        if isVisible { position() }
        else {
            panel.ignoresMouseEvents = true
            panel.orderOut(nil)
        }
    }

    func show() {
        guard isVisible else { model.openSettings?(); return }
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
        guard isVisible, let geometry else {
            panel.ignoresMouseEvents = true
            return
        }
        let size = model.isPresented ? model.renderedSize : geometry.compactSize
        let frame = geometry.frame(size: size)
        let pointer = NSEvent.mouseLocation
        let inside = frame.contains(pointer)
        let localPointer = CGPoint(x: pointer.x - frame.minX, y: frame.maxY - pointer.y)
        let hitsShape = model.islandShape.path(in: CGRect(origin: .zero, size: size)).contains(localPointer)
        panel.ignoresMouseEvents = !model.isPresented || !hitsShape
        model.setHover(inside)
    }

    private func observePresentation() {
        withObservationTracking {
            _ = model.isPresented
            _ = model.presentationWidth
            _ = model.presentationHeight
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                updateMouseInteraction()
                observePresentation()
            }
        }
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
