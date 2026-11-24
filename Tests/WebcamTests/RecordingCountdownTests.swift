import XCTest
@testable import Horus

@MainActor
final class RecordingCountdownTests: XCTestCase {
    func testRecordingCannotStartUntilAllThreeSecondsHaveElapsed() async throws {
        let sleeper = ControlledCountdownSleep()
        let started = ContinuousClock.now
        let countdown = RecordingCountdown(now: { started }, sleepUntil: sleeper.sleep)
        var shown: [Int] = []
        var recordingStarted = false
        let task = Task {
            try await countdown.run { shown.append($0) }
            recordingStarted = true
        }
        defer { task.cancel(); sleeper.resume() }

        for elapsedSeconds in 1...3 {
            let deadline = await sleeper.nextDeadline()
            XCTAssertEqual(deadline, started.advanced(by: .seconds(elapsedSeconds)))
            XCTAssertEqual(shown, Array((4 - elapsedSeconds...3).reversed()))
            XCTAssertFalse(recordingStarted, "The recording must wait for the final one-second interval too.")
            sleeper.resume()
        }
        try await task.value
        XCTAssertEqual(shown, [3, 2, 1])
        XCTAssertEqual(sleeper.waitCount, 3)
        XCTAssertTrue(recordingStarted)
    }

    func testCancelWhileShowingTwoOrOneNeverStartsRecording() async throws {
        for cancelAt in [2, 1] {
            let sleeper = ControlledCountdownSleep()
            let countdown = RecordingCountdown(sleepUntil: sleeper.sleep)
            var shown: [Int] = []
            var recordingStarted = false
            let task = Task {
                try await countdown.run { shown.append($0) }
                recordingStarted = true
            }
            defer { task.cancel(); sleeper.resume() }

            for number in (cancelAt...3).reversed() {
                _ = await sleeper.nextDeadline()
                XCTAssertEqual(shown.last, number)
                if number != cancelAt { sleeper.resume() }
            }
            task.cancel()
            // Even a sleep dependency that completes normally after cancellation cannot open the gate.
            sleeper.resume()
            do {
                try await task.value
                XCTFail("A canceled countdown must throw rather than permit recording.")
            } catch is CancellationError {
                XCTAssertFalse(recordingStarted)
                XCTAssertEqual(shown, Array((cancelAt...3).reversed()))
            }
        }
    }

    func testSleepFailureDoesNotPermitRecording() async {
        let countdown = RecordingCountdown(sleepUntil: { _ in throw TestError.interrupted })
        var shown: [Int] = []
        var recordingStarted = false
        do {
            try await countdown.run { shown.append($0) }
            recordingStarted = true
            XCTFail("Interrupted waits must fail closed.")
        } catch {
            XCTAssertEqual(shown, [3])
            XCTAssertFalse(recordingStarted)
        }
    }

    private enum TestError: Error { case interrupted }
}

/// Each wait remains suspended until the test explicitly advances it, without real-time sleeps.
@MainActor
private final class ControlledCountdownSleep {
    private var deadlines: [ContinuousClock.Instant] = []
    private var consumed = 0
    private var arrival: CheckedContinuation<ContinuousClock.Instant, Never>?
    private var pending: CheckedContinuation<Void, Error>?
    var waitCount: Int { deadlines.count }

    func sleep(until deadline: ContinuousClock.Instant) async throws {
        deadlines.append(deadline)
        if let arrival {
            self.arrival = nil
            consumed += 1
            arrival.resume(returning: deadline)
        }
        try await withCheckedThrowingContinuation { pending = $0 }
    }

    func nextDeadline() async -> ContinuousClock.Instant {
        if consumed < deadlines.count {
            defer { consumed += 1 }
            return deadlines[consumed]
        }
        return await withCheckedContinuation { arrival = $0 }
    }

    func resume() {
        let continuation = pending
        pending = nil
        continuation?.resume()
    }
}
