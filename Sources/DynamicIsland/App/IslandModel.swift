import AppKit
import Observation
import SwiftUI

nonisolated enum IslandTab: String, CaseIterable, Identifiable {
    case media, timer, shelf, recording
    var id: Self { self }
}

nonisolated struct IslandToast: Equatable {
    let title: String
    let subtitle: String
    let symbol: String
}

@Observable
final class IslandModel {
    var isExpanded = false
    var isPinned = false
    var selectedTab: IslandTab = .timer
    var notchWidth: CGFloat = 80
    var topInset: CGFloat = 0
    var compactWidth: CGFloat = 232
    var compactHeight: CGFloat = 36
    var toast: IslandToast?
    let timer = FocusTimer()
    let battery = BatteryMonitor()
    let shelf = FileShelf()
    let media = MediaController()
    let audio = AudioMonitor()
    let recorder = VoiceRecorder()
    let preferences: Preferences
    var openSettings: (() -> Void)?
    var showIsland: (() -> Void)?
    var onLayoutChange: (() -> Void)?
    var onExpand: (() -> Void)?
    var onVisibilityChange: (() -> Void)?
    @ObservationIgnored private var hoverTask: Task<Void, Never>?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var hovering = false
    @ObservationIgnored var renderedSize = CGSize(width: 232, height: 36)

    init(preferences: Preferences = Preferences()) {
        self.preferences = preferences
    }

    var isEnabled: Bool { preferences.islandEnabled }

    var hasActivity: Bool {
        timer.isActive || recorder.isActive || media.isPlaying || audio.isMicrophoneInUse
    }

    var isPresented: Bool { isEnabled && (isExpanded || hasActivity || toast != nil) }
    var presentationWidth: CGFloat {
        isExpanded ? 440 : toast != nil ? max(compactWidth, 360) : compactWidth
    }
    var presentationHeight: CGFloat {
        isExpanded ? 330 : toast != nil ? max(compactHeight, 38) + 72 : compactHeight
    }
    var islandShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: topInset > 0 ? 6 : 22,
            bottomLeadingRadius: isExpanded ? 28 : 18,
            bottomTrailingRadius: isExpanded ? 28 : 18,
            topTrailingRadius: topInset > 0 ? 6 : 22,
            style: .continuous
        )
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        preferences.islandEnabled = enabled
        hovering = false
        if !enabled { collapse() }
        onVisibilityChange?()
    }

    func toggleEnabled() { setEnabled(!isEnabled) }

    func expand(takeFocus: Bool = false) {
        guard isEnabled else { return }
        hoverTask?.cancel()
        if !isExpanded {
            if recorder.isActive { selectedTab = .recording }
            else if timer.isActive { selectedTab = .timer }
            else if media.hasTrack { selectedTab = .media }
        }
        isExpanded = true
        onLayoutChange?()
        if takeFocus { onExpand?() }
    }

    func collapse() {
        hoverTask?.cancel()
        isPinned = false
        isExpanded = false
        toast = nil
        toastTask?.cancel()
        onLayoutChange?()
    }

    func toggleExpanded() {
        if isExpanded { collapse() } else { expand(takeFocus: true) }
    }

    func setHover(_ inside: Bool) {
        guard isEnabled else { return }
        guard hovering != inside else { return }
        hovering = inside
        hoverTask?.cancel()
        if inside {
            guard preferences.expandOnHover, !isExpanded else { return }
            hoverTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(180))
                guard !Task.isCancelled else { return }
                self?.expand()
            }
        } else {
            guard isExpanded, !isPinned, toast == nil else { return }
            hoverTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled, let self, !isPinned else { return }
                collapse()
            }
        }
    }

    func showToast(_ value: IslandToast) {
        guard isEnabled, preferences.showActivityAlerts else { return }
        toastTask?.cancel()
        toast = value
        onLayoutChange?()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let self else { return }
            toast = nil
            if isExpanded, !hovering, !isPinned { collapse() }
            onLayoutChange?()
        }
    }
}

@Observable
final class Preferences {
    var islandEnabled: Bool { didSet { save() } }
    var expandOnHover: Bool { didSet { save() } }
    var showActivityAlerts: Bool { didSet { save() } }
    var playTimerSound: Bool { didSet { save() } }
    var displayID: String { didSet { save(); onDisplayChange?() } }
    var onDisplayChange: (() -> Void)?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        islandEnabled = defaults.object(forKey: "islandEnabled") as? Bool ?? true
        expandOnHover = defaults.object(forKey: "expandOnHover") as? Bool ?? true
        showActivityAlerts = defaults.object(forKey: "showActivityAlerts") as? Bool ?? true
        playTimerSound = defaults.object(forKey: "playTimerSound") as? Bool ?? true
        displayID = defaults.string(forKey: "displayID") ?? "automatic"
    }

    private func save() {
        defaults.set(islandEnabled, forKey: "islandEnabled")
        defaults.set(expandOnHover, forKey: "expandOnHover")
        defaults.set(showActivityAlerts, forKey: "showActivityAlerts")
        defaults.set(playTimerSound, forKey: "playTimerSound")
        defaults.set(displayID, forKey: "displayID")
    }
}
