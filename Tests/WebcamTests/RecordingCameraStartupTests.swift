import XCTest
@testable import Horus

@MainActor
final class RecordingCameraStartupTests: XCTestCase {
    func testCameraStartsOnceOnlyAfterPermissionsAndCountdownAreHidden() async throws {
        let gate = CountdownGate()
        var events: [String] = []
        var countdownVisible = false
        var cameraStarts = 0
        let task = Task {
            try await RecordingCameraStartup.run(
                preparePermissions: { events.append("permissions") },
                countdown: {
                    events.append("countdown")
                    countdownVisible = true
                    await gate.wait()
                },
                hideCountdown: {
                    countdownVisible = false
                    events.append("hidden")
                },
                startRecording: {
                    XCTAssertFalse(countdownVisible)
                    cameraStarts += 1
                    events.append("camera")
                })
        }
        defer { task.cancel(); gate.resume() }

        await gate.waitUntilSuspended()
        XCTAssertEqual(events, ["permissions", "countdown"])
        XCTAssertTrue(countdownVisible)
        XCTAssertEqual(cameraStarts, 0, "The complete visible countdown must keep hardware closed.")
        gate.resume()
        try await task.value
        XCTAssertEqual(events, ["permissions", "countdown", "hidden", "camera"])
        XCTAssertEqual(cameraStarts, 1)
    }

    func testCancellationDuringCountdownDoesNotStartCameraEvenIfWaitReturnsNormally() async {
        let gate = CountdownGate()
        var cameraStarted = false
        var countdownHidden = false
        let task = Task {
            try await RecordingCameraStartup.run(
                preparePermissions: {},
                countdown: { await gate.wait() },
                hideCountdown: { countdownHidden = true },
                startRecording: { cameraStarted = true })
        }
        defer { task.cancel(); gate.resume() }

        await gate.waitUntilSuspended()
        task.cancel()
        gate.resume()
        do {
            try await task.value
            XCTFail("Cancellation must reject hardware startup.")
        } catch is CancellationError {
            XCTAssertTrue(countdownHidden)
            XCTAssertFalse(cameraStarted)
        } catch { XCTFail("Unexpected error: \(error)") }
    }

    func testPermissionFailureNeverShowsCountdownOrStartsCamera() async {
        var countdownShown = false
        var cameraStarted = false
        do {
            try await RecordingCameraStartup.run(
                preparePermissions: { throw StartupFailure.denied },
                countdown: { countdownShown = true },
                hideCountdown: {},
                startRecording: { cameraStarted = true })
            XCTFail("Denied permissions must fail startup.")
        } catch StartupFailure.denied {
            XCTAssertFalse(countdownShown)
            XCTAssertFalse(cameraStarted)
        } catch { XCTFail("Unexpected error: \(error)") }
    }

    func testCountdownFailureNeverStartsCamera() async {
        var cameraStarted = false
        do {
            try await RecordingCameraStartup.run(
                preparePermissions: {},
                countdown: { throw StartupFailure.interrupted },
                hideCountdown: {},
                startRecording: { cameraStarted = true })
            XCTFail("An interrupted countdown must fail startup.")
        } catch StartupFailure.interrupted {
            XCTAssertFalse(cameraStarted)
        } catch { XCTFail("Unexpected error: \(error)") }
    }

    private enum StartupFailure: Error { case denied, interrupted }
}

@MainActor
private final class CountdownGate {
    private var pending: CheckedContinuation<Void, Never>?
    private var arrival: CheckedContinuation<Void, Never>?

    func wait() async {
        await withCheckedContinuation { continuation in
            pending = continuation
            arrival?.resume()
            arrival = nil
        }
    }

    func waitUntilSuspended() async {
        if pending != nil { return }
        await withCheckedContinuation { arrival = $0 }
    }

    func resume() {
        let continuation = pending
        pending = nil
        continuation?.resume()
    }
}
