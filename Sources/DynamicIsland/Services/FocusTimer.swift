import AppKit
import Foundation
import IslandCore
import Observation

@MainActor
@Observable
final class FocusTimer {
    var selectedMinutes = 25
    private(set) var session = FocusSession()
    private(set) var now = Date()
    @ObservationIgnored var onCompletion: (() -> Void)?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?

    init() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    isolated deinit {
        timer?.invalidate()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
    }

    var remainingSeconds: Int {
        session.state == .idle ? selectedMinutes * 60 : session.remainingSeconds(at: now)
    }
    var formattedRemaining: String { FocusSession.formatted(seconds: remainingSeconds) }
    var progress: Double { session.progress(at: now) }
    var isRunning: Bool { session.isRunning }
    var isPaused: Bool { session.isPaused }
    var isComplete: Bool { session.isComplete }
    var isActive: Bool { session.isActive }

    func start(minutes: Int) {
        selectedMinutes = min(180, max(1, minutes))
        now = Date()
        session.start(duration: TimeInterval(selectedMinutes * 60), at: now)
        startTicking()
    }

    func pause() {
        let wasRunning = session.isRunning
        now = Date()
        session.pause(at: now)
        stopTicking()
        if wasRunning && session.isComplete { onCompletion?() }
    }

    func resume() {
        guard session.isPaused else { return }
        now = Date()
        session.resume(at: now)
        startTicking()
    }

    func reset() {
        stopTicking()
        now = Date()
        session.reset(duration: TimeInterval(selectedMinutes * 60))
    }

    func tick() {
        guard session.isRunning else { return }
        now = Date()
        if session.tick(at: now) {
            stopTicking()
            onCompletion?()
        }
    }

    private func startTicking() {
        stopTicking()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTicking() {
        timer?.invalidate()
        timer = nil
    }
}
