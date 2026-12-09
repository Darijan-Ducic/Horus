import XCTest
@testable import Horus

@MainActor
final class RecordingCountdownTests: XCTestCase {
    func testRecordingCannotStartUntilThreeTwoOneAndStartHaveFinished() async throws {
        let sleeper = ControlledCountdownSleep()
        let started = ContinuousClock.now
        var currentTime = started
        let countdown = RecordingCountdown(now: { currentTime }, sleepUntil: sleeper.sleep)
        let expectedPhases: [RecordingCountdown.Phase] = [.three, .two, .one, .start]
        let expectedOffsets: [Duration] = [.seconds(1), .seconds(2), .seconds(3), .milliseconds(3500)]
        var shown: [RecordingCountdown.Phase] = []
        var recordingStarted = false
        let task = Task {
            try await countdown.run { shown.append($0) }
            recordingStarted = true
        }
        defer { task.cancel(); sleeper.resume() }

        for index in expectedPhases.indices {
            let deadline = await sleeper.nextDeadline()
            XCTAssertEqual(deadline, started.advanced(by: expectedOffsets[index]))
            XCTAssertEqual(shown, Array(expectedPhases.prefix(index + 1)))
            XCTAssertFalse(recordingStarted, "Recording must also wait for the half-second START interval.")
            currentTime = deadline
            sleeper.resume()
        }
        try await task.value
        XCTAssertEqual(shown.map(\.displayText), ["3", "2", "1", "START"])
        XCTAssertEqual(sleeper.waitCount, 4)
        XCTAssertTrue(recordingStarted)
    }

    func testEachPhaseReceivesFullHoldAfterRenderingDelay() async throws {
        let sleeper = ControlledCountdownSleep()
        let started = ContinuousClock.now
        var currentTime = started
        let countdown = RecordingCountdown(now: { currentTime }, sleepUntil: sleeper.sleep)
        let task = Task {
            try await countdown.run { _ in
                currentTime = currentTime.advanced(by: .milliseconds(200))
            }
        }
        defer { task.cancel(); sleeper.resume() }

        // Each presentation takes 200 ms after the previous deadline has elapsed.
        for offset in [1200, 2400, 3600, 4300] {
            let deadline = await sleeper.nextDeadline()
            XCTAssertEqual(deadline, started.advanced(by: .milliseconds(offset)))
            currentTime = deadline
            sleeper.resume()
        }
        try await task.value
    }

    func testLateWakeKeepsTwoOneAndStartVisibleForTheirFullHolds() async throws {
        let sleeper = ControlledCountdownSleep()
        let started = ContinuousClock.now
        var currentTime = started
        let countdown = RecordingCountdown(now: { currentTime }, sleepUntil: sleeper.sleep)
        var shown: [RecordingCountdown.Phase] = []
        var recordingStarted = false
        let task = Task {
            try await countdown.run { shown.append($0) }
            recordingStarted = true
        }
        defer { task.cancel(); sleeper.resume() }

        let firstDeadline = await sleeper.nextDeadline()
        XCTAssertEqual(firstDeadline, started.advanced(by: .seconds(1)))
        XCTAssertEqual(shown, [.three])
        // The main thread resumes after the entire original 3.5-second sequence was due.
        currentTime = started.advanced(by: .seconds(4))
        sleeper.resume()

        let expectedPhases: [RecordingCountdown.Phase] = [.three, .two, .one, .start]
        let expectedOffsets: [Duration] = [.seconds(5), .seconds(6), .milliseconds(6500)]
        let expectedHolds: [Duration] = [.seconds(1), .seconds(1), .milliseconds(500)]
        for index in expectedOffsets.indices {
            let deadline = await sleeper.nextDeadline()
            XCTAssertEqual(deadline, started.advanced(by: expectedOffsets[index]))
            XCTAssertEqual(deadline, currentTime.advanced(by: expectedHolds[index]))
            XCTAssertEqual(shown, Array(expectedPhases.prefix(index + 2)))
            XCTAssertFalse(recordingStarted, "A late wake must not skip a visible phase or open the recording gate.")
            currentTime = deadline
            sleeper.resume()
        }
        try await task.value
        XCTAssertEqual(shown.map(\.displayText), ["3", "2", "1", "START"])
        XCTAssertTrue(recordingStarted)
    }

    func testCancellationDuringAnyPhaseNeverStartsRecording() async throws {
        let expectedPhases: [RecordingCountdown.Phase] = [.three, .two, .one, .start]
        for cancelIndex in expectedPhases.indices {
            let sleeper = ControlledCountdownSleep()
            let countdown = RecordingCountdown(sleepUntil: sleeper.sleep)
            var shown: [RecordingCountdown.Phase] = []
            var recordingStarted = false
            let task = Task {
                try await countdown.run { shown.append($0) }
                recordingStarted = true
            }
            defer { task.cancel(); sleeper.resume() }

            for index in 0...cancelIndex {
                _ = await sleeper.nextDeadline()
                XCTAssertEqual(shown.last, expectedPhases[index])
                if index != cancelIndex { sleeper.resume() }
            }
            task.cancel()
            // Even a sleep dependency that completes normally after cancellation cannot open the gate.
            sleeper.resume()
            do {
                try await task.value
                XCTFail("A canceled countdown must throw rather than permit recording.")
            } catch is CancellationError {
                XCTAssertFalse(recordingStarted)
                XCTAssertEqual(shown, Array(expectedPhases.prefix(cancelIndex + 1)))
            }
        }
    }

    func testCancellationBeforeFirstPhaseNeverShowsOrStartsRecording() async throws {
        let countdown = RecordingCountdown(sleepUntil: { _ in XCTFail("A canceled sequence must not wait.") })
        var shown: [RecordingCountdown.Phase] = []
        var recordingStarted = false
        let task = Task {
            try await countdown.run { shown.append($0) }
            recordingStarted = true
        }
        task.cancel()
        do {
            try await task.value
            XCTFail("Cancellation must keep the recording gate closed.")
        } catch is CancellationError {
            XCTAssertTrue(shown.isEmpty)
            XCTAssertFalse(recordingStarted)
        }
    }

    func testSleepFailureDuringAnyPhaseDoesNotPermitRecording() async throws {
        let expectedPhases: [RecordingCountdown.Phase] = [.three, .two, .one, .start]
        for failureIndex in expectedPhases.indices {
            let sleeper = ControlledCountdownSleep()
            let countdown = RecordingCountdown(sleepUntil: sleeper.sleep)
            var shown: [RecordingCountdown.Phase] = []
            var recordingStarted = false
            let task = Task {
                try await countdown.run { shown.append($0) }
                recordingStarted = true
            }
            defer { task.cancel(); sleeper.resume() }

            for index in 0...failureIndex {
                _ = await sleeper.nextDeadline()
                if index != failureIndex { sleeper.resume() }
            }
            sleeper.resume(throwing: TestError.interrupted)
            do {
                try await task.value
                XCTFail("Interrupted waits must fail closed, including during START.")
            } catch TestError.interrupted {
                XCTAssertEqual(shown, Array(expectedPhases.prefix(failureIndex + 1)))
                XCTAssertFalse(recordingStarted)
            }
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

    func resume(throwing error: Error? = nil) {
        let continuation = pending
        pending = nil
        if let error {
            continuation?.resume(throwing: error)
        } else {
            continuation?.resume()
        }
    }
}
