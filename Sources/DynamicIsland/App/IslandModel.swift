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
    let preferences = Preferences()
    var openSettings: (() -> Void)?
    var showIsland: (() -> Void)?
    var onLayoutChange: (() -> Void)?
    var onExpand: (() -> Void)?
    @ObservationIgnored private var hoverTask: Task<Void, Never>?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var hovering = false
    @ObservationIgnored private var toastOpenedIsland = false

    func expand(takeFocus: Bool = false) {
        hoverTask?.cancel()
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
        guard preferences.showActivityAlerts else { return }
        toastTask?.cancel()
        if toast == nil { toastOpenedIsland = !isExpanded }
        toast = value
        expand()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let self else { return }
            toast = nil
            if toastOpenedIsland, !hovering, !isPinned { collapse() }
        }
    }
}

@Observable
final class Preferences {
    var expandOnHover: Bool { didSet { save() } }
    var showActivityAlerts: Bool { didSet { save() } }
    var playTimerSound: Bool { didSet { save() } }
    var displayID: String { didSet { save(); onDisplayChange?() } }
    var onDisplayChange: (() -> Void)?

    init() {
        let defaults = UserDefaults.standard
        expandOnHover = defaults.object(forKey: "expandOnHover") as? Bool ?? true
        showActivityAlerts = defaults.object(forKey: "showActivityAlerts") as? Bool ?? true
        playTimerSound = defaults.object(forKey: "playTimerSound") as? Bool ?? true
        displayID = defaults.string(forKey: "displayID") ?? "automatic"
    }

    private func save() {
        let defaults = UserDefaults.standard
        defaults.set(expandOnHover, forKey: "expandOnHover")
        defaults.set(showActivityAlerts, forKey: "showActivityAlerts")
        defaults.set(playTimerSound, forKey: "playTimerSound")
        defaults.set(displayID, forKey: "displayID")
    }
}
