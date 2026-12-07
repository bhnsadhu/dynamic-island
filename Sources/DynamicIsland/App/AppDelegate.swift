import AppKit
import Carbon
import Observation
import OSLog
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = IslandModel()
    private var island: IslandWindowController?
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var shortcut: GlobalShortcut?
    private var wakeObserver: NSObjectProtocol?
    private var lastPluggedIn = false
    private var lastLowBattery = false
    private var lastOutput = ""
    private var awaitingRecordingSave = false
    private var powerMenuItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let argument = CommandLine.arguments.firstIndex(of: "--screenshots"),
           CommandLine.arguments.indices.contains(argument + 1) {
            do {
                try ScreenshotExporter.export(model: model, to: URL(fileURLWithPath: CommandLine.arguments[argument + 1], isDirectory: true))
            } catch {
                Logger(subsystem: "com.bhanusadhu.dynamic-island", category: "screenshots").error("Export failed: \(error.localizedDescription)")
            }
            NSApp.terminate(nil)
            return
        }
        if let bundleID = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).count > 1 {
            NSApp.terminate(nil)
            return
        }
        island = IslandWindowController(model: model)
        model.openSettings = { [weak self] in self?.showSettings() }
        model.showIsland = { [weak self] in self?.island?.show() }
        shortcut = GlobalShortcut { [weak self] in
            guard let self else { return }
            if model.isExpanded { model.collapse() } else { island?.show() }
        }
        configureMenu()
        configureActivities()
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.island?.position() } }
        let launchEvent = NSAppleEventManager.shared().currentAppleEvent
        let launchedAtLogin = launchEvent?.eventID == kAEOpenApplication
            && launchEvent?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if !launchedAtLogin, !CommandLine.arguments.contains("--smoke-test") {
            showSettings()
        }
        if CommandLine.arguments.contains("--expanded") { island?.show() }
        if CommandLine.arguments.contains("--smoke-test") {
            model.timer.start(minutes: 1)
            island?.show()
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(3))
                self?.model.timer.reset()
                NSApp.terminate(nil)
            }
        }
    }

    private func configureMenu() {
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "capsule.inset.filled", accessibilityDescription: "Dynamic Island")
        let menu = NSMenu()
        menu.delegate = self
        let powerItem = item(title: "", action: #selector(toggleVisibility))
        powerMenuItem = powerItem
        menu.addItem(powerItem)
        updatePowerMenuItem()
        menu.addItem(item(title: "Open controls…", action: #selector(showSettings), key: ","))
        menu.addItem(.separator())
        menu.addItem(item(title: "Open Dynamic Island", action: #selector(openIsland)))
        menu.addItem(.separator())
        menu.addItem(item(title: "Start 25-minute timer", action: #selector(startTimer)))
        menu.addItem(.separator())
        menu.addItem(item(title: "Quit Dynamic Island", action: #selector(quit), key: "q"))
        status.menu = menu
        statusItem = status
    }

    func menuWillOpen(_ menu: NSMenu) { updatePowerMenuItem() }

    private func updatePowerMenuItem() {
        powerMenuItem?.title = model.isEnabled ? "Turn Dynamic Island off" : "Turn Dynamic Island on"
        powerMenuItem?.image = NSImage(systemSymbolName: "power", accessibilityDescription: nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    private func item(title: String, action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func configureActivities() {
        model.timer.onCompletion = { [weak self] in
            guard let self else { return }
            model.selectedTab = .timer
            model.showToast(IslandToast(title: "Time’s up", subtitle: "Your focus session is complete.", symbol: "checkmark.circle.fill"))
            if model.preferences.playTimerSound { NSSound(named: "Glass")?.play() }
        }
        lastPluggedIn = model.battery.isPluggedIn
        lastLowBattery = (model.battery.percent ?? 100) <= 20
        trackBattery()
        lastOutput = model.audio.outputName
        model.audio.onChange = { [weak self] in
            guard let self else { return }
            let outputChanged = lastOutput != model.audio.outputName
            lastOutput = model.audio.outputName
            guard !model.isExpanded else { return }
            model.showToast(IslandToast(
                title: outputChanged ? model.audio.outputName : model.audio.isMuted ? "Sound muted" : "Volume",
                subtitle: outputChanged ? "Audio output connected" : "\(Int(model.audio.volume * 100))% · \(model.audio.outputName)",
                symbol: outputChanged ? "headphones" : model.audio.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill"))
        }
        model.audio.onMicrophoneChange = { [weak self] in
            guard let self, model.audio.isMicrophoneInUse, !model.recorder.isRecording else { return }
            model.showToast(IslandToast(title: "Microphone in use", subtitle: model.audio.inputName, symbol: "mic.fill"))
        }
    }

    private func trackBattery() {
        withObservationTracking {
            _ = model.battery.isPluggedIn
            _ = model.battery.percent
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let plugged = model.battery.isPluggedIn
                let low = (model.battery.percent ?? 100) <= 20
                if plugged != lastPluggedIn {
                    model.showToast(IslandToast(title: plugged ? "Power connected" : "On battery",
                        subtitle: model.battery.percent.map { "Battery at \($0)%" } ?? "", symbol: model.battery.symbolName))
                } else if low, !lastLowBattery, !plugged {
                    model.showToast(IslandToast(title: "Low battery", subtitle: "Connect your Mac to power", symbol: "battery.25percent"))
                }
                lastPluggedIn = plugged
                lastLowBattery = low
                trackBattery()
            }
        }
    }

    @objc private func openIsland() { island?.show() }
    @objc private func toggleVisibility() {
        island?.toggleVisibility()
        updatePowerMenuItem()
    }
    @objc private func startTimer() {
        model.timer.start(minutes: 25)
        model.selectedTab = .timer
        island?.show()
    }

    @objc private func showSettings() {
        if settingsWindow == nil {
            let view = SettingsView(model: model, shortcutAvailable: shortcut?.isRegistered ?? false)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 670),
                styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            window.title = "Dynamic Island"
            window.contentView = NSHostingView(rootView: view)
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func quit() { NSApp.terminate(nil) }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if model.recorder.isActive || model.recorder.isSaving {
            awaitingRecordingSave = true
            model.recorder.onFinish = { [weak self] in
                guard let self, awaitingRecordingSave else { return }
                awaitingRecordingSave = false
                NSApp.reply(toApplicationShouldTerminate: true)
            }
            model.recorder.stop()
            return .terminateLater
        }
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        island?.stop()
        shortcut?.stop()
        model.media.stop()
        model.audio.stop()
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
    }
}
