import Foundation

/// A countdown whose deadline continues to advance while the computer sleeps.
public struct FocusSession: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        case idle
        case running(deadline: Date)
        case paused(remaining: TimeInterval)
        case completed
    }

    public private(set) var state: State = .idle
    public private(set) var duration: TimeInterval

    public init(duration: TimeInterval = 25 * 60) {
        self.duration = Self.validDuration(duration)
    }

    public var isRunning: Bool {
        if case .running = state { return true }
        return false
    }

    public var isPaused: Bool {
        if case .paused = state { return true }
        return false
    }

    public var isComplete: Bool { state == .completed }
    public var isActive: Bool { isRunning || isPaused }

    public func remaining(at now: Date) -> TimeInterval {
        switch state {
        case .idle: duration
        case .running(let deadline): min(duration, max(0, deadline.timeIntervalSince(now)))
        case .paused(let remaining): remaining
        case .completed: 0
        }
    }

    public func remainingSeconds(at now: Date) -> Int {
        Int(ceil(remaining(at: now)))
    }

    public func progress(at now: Date) -> Double {
        min(1, max(0, 1 - remaining(at: now) / duration))
    }

    public mutating func start(duration: TimeInterval, at now: Date) {
        self.duration = Self.validDuration(duration)
        state = .running(deadline: now.addingTimeInterval(self.duration))
    }

    public mutating func pause(at now: Date) {
        guard isRunning else { return }
        let remaining = remaining(at: now)
        state = remaining > 0 ? .paused(remaining: remaining) : .completed
    }

    public mutating func resume(at now: Date) {
        guard case .paused(let remaining) = state else { return }
        state = .running(deadline: now.addingTimeInterval(remaining))
    }

    /// Returns true only on the transition to completion.
    @discardableResult
    public mutating func tick(at now: Date) -> Bool {
        guard isRunning, remaining(at: now) <= 0 else { return false }
        state = .completed
        return true
    }

    public mutating func reset(duration: TimeInterval? = nil) {
        if let duration { self.duration = Self.validDuration(duration) }
        state = .idle
    }

    public static func formatted(seconds: Int) -> String {
        let seconds = max(0, seconds)
        let minutes = seconds / 60
        let remainder = seconds % 60
        return "\(minutes):\(remainder < 10 ? "0" : "")\(remainder)"
    }

    private static func validDuration(_ duration: TimeInterval) -> TimeInterval {
        guard duration.isFinite else { return 25 * 60 }
        return min(24 * 60 * 60, max(1, duration))
    }
}
