import Foundation
import Testing
@testable import IslandCore

struct FocusSessionTests {
    let start = Date(timeIntervalSince1970: 1_000)

    @Test func countdownUsesDeadlineAcrossSleep() {
        var session = FocusSession()
        session.start(duration: 1_500, at: start)
        #expect(session.remainingSeconds(at: start.addingTimeInterval(100)) == 1_400)
        let completed = session.tick(at: start.addingTimeInterval(2_000))
        #expect(completed)
        #expect(session.isComplete)
        #expect(session.remainingSeconds(at: start.addingTimeInterval(2_000)) == 0)
        #expect(session.progress(at: start.addingTimeInterval(2_000)) == 1)
        let repeatedCompletion = session.tick(at: start.addingTimeInterval(2_001))
        #expect(!repeatedCompletion)
    }

    @Test func pausePreservesTimeAndResumeCreatesNewDeadline() {
        var session = FocusSession()
        session.start(duration: 60, at: start)
        session.pause(at: start.addingTimeInterval(12.25))
        #expect(session.isPaused)
        #expect(session.remainingSeconds(at: start.addingTimeInterval(5_000)) == 48)
        session.resume(at: start.addingTimeInterval(5_000))
        #expect(session.isRunning)
        #expect(session.remainingSeconds(at: start.addingTimeInterval(5_010)) == 38)
        let beforeDeadline = session.tick(at: start.addingTimeInterval(5_047))
        let afterDeadline = session.tick(at: start.addingTimeInterval(5_048))
        #expect(!beforeDeadline)
        #expect(afterDeadline)
    }

    @Test func pausingExpiredTimerCompletesIt() {
        var session = FocusSession()
        session.start(duration: 60, at: start)
        session.pause(at: start.addingTimeInterval(100))
        #expect(session.isComplete)
        session.resume(at: start.addingTimeInterval(120))
        #expect(session.isComplete)
    }

    @Test func resetClearsStateAndCanSelectDuration() {
        var session = FocusSession()
        session.start(duration: 60, at: start)
        session.reset(duration: 300)
        #expect(session.state == .idle)
        #expect(!session.isActive)
        #expect(session.remainingSeconds(at: start) == 300)
        #expect(session.progress(at: start) == 0)
    }

    @Test func ignoresInvalidStateTransitions() {
        var session = FocusSession()
        session.pause(at: start)
        session.resume(at: start)
        #expect(session.state == .idle)
        session.start(duration: 60, at: start)
        session.resume(at: start.addingTimeInterval(20))
        #expect(session.remainingSeconds(at: start.addingTimeInterval(20)) == 40)
    }

    @Test func clockMovingBackwardCannotExceedDuration() {
        var session = FocusSession()
        session.start(duration: 60, at: start)
        #expect(session.remainingSeconds(at: start.addingTimeInterval(-100)) == 60)
        #expect(session.progress(at: start.addingTimeInterval(-100)) == 0)
    }

    @Test(arguments: [Double.nan, Double.infinity, -1, 0, 1_000_000])
    func durationIsAlwaysFiniteAndBounded(duration: Double) {
        let session = FocusSession(duration: duration)
        #expect(session.duration.isFinite)
        #expect(session.duration >= 1)
        #expect(session.duration <= 86_400)
    }

    @Test(arguments: zip([0, 9, 60, 1_500, 3_600, -1], ["0:00", "0:09", "1:00", "25:00", "60:00", "0:00"]))
    func formatsRemainingTime(seconds: Int, expected: String) {
        #expect(FocusSession.formatted(seconds: seconds) == expected)
    }
}
