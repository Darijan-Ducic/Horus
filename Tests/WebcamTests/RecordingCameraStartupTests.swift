import XCTest
@testable import Horus

@MainActor
final class RecordingCameraStartupTests: XCTestCase {
    func testCameraWarmupOverlapsCountdownAndFastCameraWaitsForCountdown() async throws {
        let cameraGate = StartupGate()
        let countdownGate = StartupGate()
        let cameraReady = StartupSignal()
        var permissionsReady = false
        var countdownVisible = false
        var cameraPrepared = false
        var countdownFinished = false
        var hideCount = 0
        var recordingStarts = 0
        let task = Task {
            try await RecordingCameraStartup.run(
                preparePermissions: { permissionsReady = true },
                prepareCamera: {
                    XCTAssertTrue(permissionsReady)
                    await cameraGate.wait()
                    cameraPrepared = true
                    cameraReady.signal()
                },
                prepareCapture: {},
                countdown: {
                    XCTAssertTrue(permissionsReady)
                    countdownVisible = true
                    await countdownGate.wait()
                    countdownFinished = true
                },
                hideCountdown: {
                    countdownVisible = false
                    hideCount += 1
                },
                startRecording: {
                    XCTAssertTrue(cameraPrepared)
                    XCTAssertTrue(countdownFinished)
                    XCTAssertFalse(countdownVisible)
                    recordingStarts += 1
                })
        }
        defer { task.cancel(); cameraGate.resume(); countdownGate.resume() }

        await cameraGate.waitUntilSuspended()
        await countdownGate.waitUntilSuspended()
        XCTAssertTrue(countdownVisible, "Camera warmup and the visible countdown must overlap.")
        XCTAssertEqual(recordingStarts, 0)

        cameraGate.resume()
        await cameraReady.wait()
        XCTAssertTrue(countdownVisible)
        XCTAssertEqual(hideCount, 0)
        XCTAssertEqual(recordingStarts, 0, "A fast camera must still wait for the full countdown.")

        countdownGate.resume()
        try await task.value
        XCTAssertEqual(hideCount, 1)
        XCTAssertEqual(recordingStarts, 1)
    }

    func testSlowCameraKeepsStartVisibleAfterCountdownUntilCameraIsReady() async throws {
        let cameraGate = StartupGate()
        let countdownGate = StartupGate()
        let countdownReady = StartupSignal()
        var countdownLabel: String?
        var cameraPrepared = false
        var hideCount = 0
        var recordingStarts = 0
        let task = Task {
            try await RecordingCameraStartup.run(
                preparePermissions: {},
                prepareCamera: {
                    await cameraGate.wait()
                    cameraPrepared = true
                },
                prepareCapture: {},
                countdown: {
                    countdownLabel = "3"
                    await countdownGate.wait()
                    countdownLabel = "START"
                    countdownReady.signal()
                },
                hideCountdown: {
                    countdownLabel = nil
                    hideCount += 1
                },
                startRecording: {
                    XCTAssertTrue(cameraPrepared)
                    XCTAssertNil(countdownLabel)
                    recordingStarts += 1
                })
        }
        defer { task.cancel(); cameraGate.resume(); countdownGate.resume() }

        await cameraGate.waitUntilSuspended()
        await countdownGate.waitUntilSuspended()
        countdownGate.resume()
        await countdownReady.wait()
        XCTAssertEqual(countdownLabel, "START")
        XCTAssertEqual(hideCount, 0)
        XCTAssertEqual(recordingStarts, 0, "Capture must wait for a slow camera after START appears.")

        cameraGate.resume()
        try await task.value
        XCTAssertEqual(hideCount, 1)
        XCTAssertEqual(recordingStarts, 1)
    }

    func testCancellationDuringCountdownDoesNotRecordEvenIfWaitReturnsNormally() async {
        let countdownGate = StartupGate()
        let cameraReady = StartupSignal()
        var hideCount = 0
        var recordingStarted = false
        let task = Task {
            try await RecordingCameraStartup.run(
                preparePermissions: {},
                prepareCamera: { cameraReady.signal() },
                prepareCapture: {},
                countdown: { await countdownGate.wait() },
                hideCountdown: { hideCount += 1 },
                startRecording: { recordingStarted = true })
        }
        defer { task.cancel(); countdownGate.resume() }

        await countdownGate.waitUntilSuspended()
        await cameraReady.wait()
        task.cancel()
        countdownGate.resume()
        do {
            try await task.value
            XCTFail("Cancellation must reject recording startup.")
        } catch is CancellationError {
            XCTAssertEqual(hideCount, 1)
            XCTAssertFalse(recordingStarted)
        } catch { XCTFail("Unexpected error: \(error)") }
    }

    func testCancellationDuringSlowCameraWarmupDoesNotRecord() async {
        let cameraGate = StartupGate()
        let countdownReady = StartupSignal()
        var cameraFinished = false
        var hideCount = 0
        var recordingStarted = false
        let task = Task {
            try await RecordingCameraStartup.run(
                preparePermissions: {},
                prepareCamera: {
                    await cameraGate.wait()
                    cameraFinished = true
                },
                prepareCapture: {},
                countdown: { countdownReady.signal() },
                hideCountdown: { hideCount += 1 },
                startRecording: { recordingStarted = true })
        }
        defer { task.cancel(); cameraGate.resume() }

        await cameraGate.waitUntilSuspended()
        await countdownReady.wait()
        task.cancel()
        cameraGate.resume()
        do {
            try await task.value
            XCTFail("Cancellation must reject recording startup.")
        } catch is CancellationError {
            XCTAssertTrue(cameraFinished)
            XCTAssertEqual(hideCount, 1)
            XCTAssertFalse(recordingStarted)
        } catch { XCTFail("Unexpected error: \(error)") }
    }

    func testPermissionFailureNeverWarmsCameraOrShowsCountdown() async {
        var cameraPrepared = false
        var capturePrepared = false
        var countdownShown = false
        var recordingStarted = false
        do {
            try await RecordingCameraStartup.run(
                preparePermissions: { throw StartupFailure.denied },
                prepareCamera: { cameraPrepared = true },
                prepareCapture: { capturePrepared = true },
                countdown: { countdownShown = true },
                hideCountdown: {},
                startRecording: { recordingStarted = true })
            XCTFail("Denied permissions must fail startup.")
        } catch StartupFailure.denied {
            XCTAssertFalse(cameraPrepared)
            XCTAssertFalse(capturePrepared)
            XCTAssertFalse(countdownShown)
            XCTAssertFalse(recordingStarted)
        } catch { XCTFail("Unexpected error: \(error)") }
    }

    func testAlreadyCancelledStartupNeverRequestsPermissionsWarmsCameraOrShowsCountdown() async {
        let entryGate = StartupGate()
        var permissionsRequested = false
        var cameraPrepared = false
        var capturePrepared = false
        var countdownShown = false
        var recordingStarted = false
        let task = Task {
            await entryGate.wait()
            try await RecordingCameraStartup.run(
                preparePermissions: { permissionsRequested = true },
                prepareCamera: { cameraPrepared = true },
                prepareCapture: { capturePrepared = true },
                countdown: { countdownShown = true },
                hideCountdown: {},
                startRecording: { recordingStarted = true })
        }
        defer { task.cancel(); entryGate.resume() }

        await entryGate.waitUntilSuspended()
        task.cancel()
        entryGate.resume()
        do {
            try await task.value
            XCTFail("An already cancelled task must not begin startup.")
        } catch is CancellationError {
            XCTAssertFalse(permissionsRequested)
            XCTAssertFalse(cameraPrepared)
            XCTAssertFalse(capturePrepared)
            XCTAssertFalse(countdownShown)
            XCTAssertFalse(recordingStarted)
        } catch { XCTFail("Unexpected error: \(error)") }
    }

    func testCameraWarmupFailureHidesCountdownAndNeverRecords() async {
        var hideCount = 0
        var recordingStarted = false
        do {
            try await RecordingCameraStartup.run(
                preparePermissions: {},
                prepareCamera: { throw StartupFailure.cameraUnavailable },
                prepareCapture: {},
                countdown: {},
                hideCountdown: { hideCount += 1 },
                startRecording: { recordingStarted = true })
            XCTFail("A failed camera warmup must fail startup.")
        } catch StartupFailure.cameraUnavailable {
            XCTAssertEqual(hideCount, 1)
            XCTAssertFalse(recordingStarted)
        } catch { XCTFail("Unexpected error: \(error)") }
    }

    func testCountdownFailureDrainsCameraWarmupHidesCountdownAndNeverRecords() async {
        let cameraGate = StartupGate()
        let countdownFailed = StartupSignal()
        var cameraFinished = false
        var startupReturned = false
        var hideCount = 0
        var recordingStarted = false
        let task = Task {
            defer { startupReturned = true }
            try await RecordingCameraStartup.run(
                preparePermissions: {},
                prepareCamera: {
                    await cameraGate.wait()
                    cameraFinished = true
                },
                prepareCapture: {},
                countdown: {
                    countdownFailed.signal()
                    throw StartupFailure.interrupted
                },
                hideCountdown: { hideCount += 1 },
                startRecording: { recordingStarted = true })
        }
        defer { task.cancel(); cameraGate.resume() }

        await cameraGate.waitUntilSuspended()
        await countdownFailed.wait()
        XCTAssertFalse(startupReturned, "A failed countdown must drain its camera warmup before returning.")
        XCTAssertFalse(recordingStarted)
        cameraGate.resume()
        do {
            try await task.value
            XCTFail("An interrupted countdown must fail startup.")
        } catch StartupFailure.interrupted {
            XCTAssertTrue(cameraFinished)
            XCTAssertTrue(startupReturned)
            XCTAssertEqual(hideCount, 1)
            XCTAssertFalse(recordingStarted)
        } catch { XCTFail("Unexpected error: \(error)") }
    }

    func testRecordingFailureHidesCountdownExactlyOnce() async {
        var hideCount = 0
        do {
            try await RecordingCameraStartup.run(
                preparePermissions: {},
                prepareCamera: {},
                prepareCapture: {},
                countdown: {},
                hideCountdown: { hideCount += 1 },
                startRecording: {
                    XCTAssertEqual(hideCount, 1)
                    throw StartupFailure.interrupted
                })
            XCTFail("A recording failure must be propagated.")
        } catch StartupFailure.interrupted {
            XCTAssertEqual(hideCount, 1)
        } catch { XCTFail("Unexpected error: \(error)") }
    }

    func testCapturePreparationOverlapsCountdownAndDelaysCommitUntilReady() async throws {
        let cameraGate = StartupGate()
        let captureGate = StartupGate()
        let countdownGate = StartupGate()
        let cameraReady = StartupSignal()
        let countdownReady = StartupSignal()
        var cameraPrepared = false
        var capturePrepared = false
        var countdownLabel: String?
        var hideCount = 0
        var recordingStarts = 0
        let task = Task {
            try await RecordingCameraStartup.run(
                preparePermissions: {},
                prepareCamera: {
                    await cameraGate.wait()
                    cameraPrepared = true
                    cameraReady.signal()
                },
                prepareCapture: {
                    await captureGate.wait()
                    capturePrepared = true
                },
                countdown: {
                    countdownLabel = "3"
                    await countdownGate.wait()
                    countdownLabel = "START"
                    countdownReady.signal()
                },
                hideCountdown: {
                    countdownLabel = nil
                    hideCount += 1
                },
                startRecording: {
                    XCTAssertTrue(cameraPrepared)
                    XCTAssertTrue(capturePrepared)
                    XCTAssertNil(countdownLabel)
                    recordingStarts += 1
                })
        }
        defer { task.cancel(); cameraGate.resume(); captureGate.resume(); countdownGate.resume() }

        await cameraGate.waitUntilSuspended()
        await captureGate.waitUntilSuspended()
        await countdownGate.waitUntilSuspended()
        XCTAssertEqual(countdownLabel, "3", "Capture setup must already be running during the countdown.")
        cameraGate.resume()
        countdownGate.resume()
        await cameraReady.wait()
        await countdownReady.wait()
        XCTAssertEqual(countdownLabel, "START")
        XCTAssertEqual(hideCount, 0)
        XCTAssertEqual(recordingStarts, 0, "The synchronous commit must wait for capture setup.")

        captureGate.resume()
        try await task.value
        XCTAssertEqual(hideCount, 1)
        XCTAssertEqual(recordingStarts, 1)
    }

    func testCapturePreparationFailureDrainsCameraWarmupAndNeverCommits() async {
        let cameraGate = StartupGate()
        let captureGate = StartupGate()
        let countdownReady = StartupSignal()
        let captureFailed = StartupSignal()
        var cameraFinished = false
        var startupReturned = false
        var hideCount = 0
        var recordingStarted = false
        let task = Task {
            defer { startupReturned = true }
            try await RecordingCameraStartup.run(
                preparePermissions: {},
                prepareCamera: {
                    await cameraGate.wait()
                    cameraFinished = true
                },
                prepareCapture: {
                    await captureGate.wait()
                    captureFailed.signal()
                    throw StartupFailure.captureUnavailable
                },
                countdown: { countdownReady.signal() },
                hideCountdown: { hideCount += 1 },
                startRecording: { recordingStarted = true })
        }
        defer { task.cancel(); cameraGate.resume(); captureGate.resume() }

        await cameraGate.waitUntilSuspended()
        await captureGate.waitUntilSuspended()
        await countdownReady.wait()
        captureGate.resume()
        await captureFailed.wait()
        XCTAssertFalse(startupReturned, "Capture failure must not leave a camera warmup running after startup returns.")
        XCTAssertFalse(recordingStarted)
        cameraGate.resume()
        do {
            try await task.value
            XCTFail("Failed capture preparation must prevent the recording commit.")
        } catch StartupFailure.captureUnavailable {
            XCTAssertTrue(cameraFinished)
            XCTAssertTrue(startupReturned)
            XCTAssertEqual(hideCount, 1)
            XCTAssertFalse(recordingStarted)
        } catch { XCTFail("Unexpected error: \(error)") }
    }

    func testCancellationDuringCapturePreparationDrainsWarmupsAndNeverCommits() async {
        let cameraGate = StartupGate()
        let captureGate = StartupGate()
        let countdownReady = StartupSignal()
        let captureReady = StartupSignal()
        var cameraFinished = false
        var captureFinished = false
        var startupReturned = false
        var hideCount = 0
        var recordingStarted = false
        let task = Task {
            defer { startupReturned = true }
            try await RecordingCameraStartup.run(
                preparePermissions: {},
                prepareCamera: {
                    await cameraGate.wait()
                    cameraFinished = true
                },
                prepareCapture: {
                    await captureGate.wait()
                    captureFinished = true
                    captureReady.signal()
                },
                countdown: { countdownReady.signal() },
                hideCountdown: { hideCount += 1 },
                startRecording: { recordingStarted = true })
        }
        defer { task.cancel(); cameraGate.resume(); captureGate.resume() }

        await cameraGate.waitUntilSuspended()
        await captureGate.waitUntilSuspended()
        await countdownReady.wait()
        task.cancel()
        captureGate.resume()
        await captureReady.wait()
        XCTAssertFalse(startupReturned)
        XCTAssertFalse(recordingStarted)
        cameraGate.resume()
        do {
            try await task.value
            XCTFail("Cancellation during capture preparation must prevent the recording commit.")
        } catch is CancellationError {
            XCTAssertTrue(cameraFinished)
            XCTAssertTrue(captureFinished)
            XCTAssertEqual(hideCount, 1)
            XCTAssertFalse(recordingStarted)
        } catch { XCTFail("Unexpected error: \(error)") }
    }

    private enum StartupFailure: Error { case denied, interrupted, cameraUnavailable, captureUnavailable }
}

@MainActor
private final class StartupGate {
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

@MainActor
private final class StartupSignal {
    private var signaled = false
    private var pending: CheckedContinuation<Void, Never>?

    func wait() async {
        if signaled { return }
        await withCheckedContinuation { pending = $0 }
    }

    func signal() {
        signaled = true
        let continuation = pending
        pending = nil
        continuation?.resume()
    }
}
