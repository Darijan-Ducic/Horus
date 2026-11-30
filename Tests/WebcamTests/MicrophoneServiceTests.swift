import AVFoundation
import XCTest
@testable import Horus

@MainActor
final class MicrophoneServiceTests: XCTestCase {
    func testConstructionAndIdleStopNeverStartCaptureOrChangePermission() async {
        let permission = AVCaptureDevice.authorizationStatus(for: .audio)
        let driver = SuspendedMicrophoneDriver()
        let microphone = MicrophoneService(driver: driver, authorizationStatus: { permission })

        XCTAssertFalse(microphone.isRunning)
        XCTAssertFalse(microphone.isStarting)
        await microphone.stopAndWait()

        XCTAssertEqual(driver.startCount, 0)
        XCTAssertEqual(driver.stopCount, 1)
        XCTAssertEqual(driver.waitCount, 1)
        XCTAssertFalse(microphone.isRunning)
        XCTAssertEqual(AVCaptureDevice.authorizationStatus(for: .audio), permission)
    }

    func testDeniedPermissionNeverReachesCaptureDriver() async {
        let driver = SuspendedMicrophoneDriver()
        let microphone = MicrophoneService(driver: driver, authorizationStatus: { .denied })

        do {
            try await microphone.start()
            XCTFail("A denied microphone must not start capture.")
        } catch {
            XCTAssertEqual(error as? MicrophoneCaptureError, .permission)
        }

        XCTAssertEqual(driver.startCount, 0)
        XCTAssertFalse(microphone.isStarting)
        XCTAssertFalse(microphone.isRunning)
    }

    func testCancellationBeforeStartNeverReachesCaptureDriver() async {
        let driver = SuspendedMicrophoneDriver()
        let microphone = MicrophoneService(driver: driver, authorizationStatus: { .authorized })
        let task = Task { try await microphone.start() }
        task.cancel()

        do {
            try await task.value
            XCTFail("Cancelled startup must not start capture.")
        } catch is CancellationError {
        } catch { XCTFail("Unexpected error: \(error)") }

        XCTAssertEqual(driver.startCount, 0)
        XCTAssertFalse(microphone.isStarting)
        XCTAssertFalse(microphone.isRunning)
    }

    func testStopRejectsStaleSuccessfulStartupCompletion() async {
        let driver = SuspendedMicrophoneDriver()
        let microphone = MicrophoneService(driver: driver, authorizationStatus: { .authorized })
        let task = Task { try await microphone.start() }
        await driver.waitUntilStartEntered()
        XCTAssertTrue(microphone.isStarting)

        microphone.stop()
        driver.completeStart()

        do {
            try await task.value
            XCTFail("An old start completion must not reopen a stopped microphone.")
        } catch is CancellationError {
        } catch { XCTFail("Unexpected error: \(error)") }

        XCTAssertEqual(driver.stopCount, 1)
        XCTAssertFalse(microphone.isStarting)
        XCTAssertFalse(microphone.isRunning)
    }

    func testCancellationDuringStartupRejectsLateSuccess() async {
        let driver = SuspendedMicrophoneDriver()
        let microphone = MicrophoneService(driver: driver, authorizationStatus: { .authorized })
        let task = Task { try await microphone.start() }
        await driver.waitUntilStartEntered()
        task.cancel()
        driver.completeStart()

        do {
            try await task.value
            XCTFail("A cancelled microphone startup must reject late success.")
        } catch is CancellationError {
        } catch { XCTFail("Unexpected error: \(error)") }

        XCTAssertGreaterThan(driver.cancelCount, 0)
        XCTAssertFalse(microphone.isStarting)
        XCTAssertFalse(microphone.isRunning)
    }

    func testCompletedStartIsIdempotentUntilStopped() async throws {
        let driver = SuspendedMicrophoneDriver()
        let microphone = MicrophoneService(driver: driver, authorizationStatus: { .authorized })
        let task = Task { try await microphone.start() }
        await driver.waitUntilStartEntered()
        driver.completeStart()
        try await task.value
        XCTAssertTrue(microphone.isRunning)
        XCTAssertFalse(microphone.isStarting)

        try await microphone.start()
        XCTAssertEqual(driver.startCount, 1)
        await microphone.stopAndWait()
        XCTAssertFalse(microphone.isRunning)
    }

    func testRuntimeFailureClosesRunningStateAndReachesOwner() async throws {
        let failed = expectation(description: "Microphone failure reaches owner")
        let driver = SuspendedMicrophoneDriver()
        let microphone = MicrophoneService(driver: driver, authorizationStatus: { .authorized },
            onFailure: { error in
                XCTAssertEqual(error as? MicrophoneCaptureError, .disconnected)
                failed.fulfill()
            })
        let task = Task { try await microphone.start() }
        await driver.waitUntilStartEntered()
        driver.completeStart()
        try await task.value

        driver.emitFailure(.disconnected)
        await fulfillment(of: [failed], timeout: 1)

        XCTAssertFalse(microphone.isRunning)
        XCTAssertFalse(microphone.isStarting)
    }

    func testStartupFailureRejectsLateCompletionWithoutRuntimeOwnerCallback() async {
        let driver = SuspendedMicrophoneDriver()
        var runtimeFailures = 0
        let microphone = MicrophoneService(driver: driver, authorizationStatus: { .authorized },
            onFailure: { _ in runtimeFailures += 1 })
        let task = Task { try await microphone.start() }
        await driver.waitUntilStartEntered()

        driver.emitFailure(.disconnected)
        let deadline = ContinuousClock.now.advanced(by: .seconds(1))
        while microphone.isStarting, ContinuousClock.now < deadline { await Task.yield() }
        XCTAssertFalse(microphone.isStarting, "The startup failure must invalidate its request.")
        driver.completeStart()

        do {
            try await task.value
            XCTFail("A failed startup must reject even a later successful driver completion.")
        } catch is CancellationError {
        } catch { XCTFail("Unexpected error: \(error)") }

        XCTAssertEqual(runtimeFailures, 0, "Startup errors belong to start(), not the runtime owner callback.")
        XCTAssertFalse(microphone.isStarting)
        XCTAssertFalse(microphone.isRunning)
    }

    func testStoppedGenerationIgnoresDelayedRuntimeFailure() async throws {
        let failed = expectation(description: "Stopped microphone must ignore old failure")
        failed.isInverted = true
        let driver = SuspendedMicrophoneDriver()
        let microphone = MicrophoneService(driver: driver, authorizationStatus: { .authorized },
            onFailure: { _ in failed.fulfill() })
        let task = Task { try await microphone.start() }
        await driver.waitUntilStartEntered()
        driver.completeStart()
        try await task.value

        microphone.stop()
        driver.emitFailure(.disconnected)
        await fulfillment(of: [failed], timeout: 0.1)

        XCTAssertFalse(microphone.isRunning)
        XCTAssertFalse(microphone.isStarting)
    }
}

/// Deliberately ignores cancellation until completion to exercise the service's generation guard.
private final class SuspendedMicrophoneDriver: MicrophoneCaptureDriving, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?
    private var startWaiters: [CheckedContinuation<Void, Never>] = []
    private var starts = 0
    private var stops = 0
    private var cancels = 0
    private var waits = 0
    private var failureHandler: (@Sendable (Int, Error) -> Void)?
    private var latestRequest = 0

    var startCount: Int { lock.withLock { starts } }
    var stopCount: Int { lock.withLock { stops } }
    var cancelCount: Int { lock.withLock { cancels } }
    var waitCount: Int { lock.withLock { waits } }

    func start(requestID: Int) async throws {
        try await withCheckedThrowingContinuation { pending in
            let waiters = lock.withLock {
                starts += 1
                latestRequest = requestID
                continuation = pending
                let waiters = startWaiters
                startWaiters.removeAll()
                return waiters
            }
            waiters.forEach { $0.resume() }
        }
    }

    func cancel(requestID: Int) { lock.withLock { cancels += 1 } }
    func stop() { lock.withLock { stops += 1 } }
    func waitForPendingOperations() async { markWait() }
    func setFailureHandler(_ handler: @escaping @Sendable (Int, Error) -> Void) {
        lock.withLock { failureHandler = handler }
    }
    private func markWait() { lock.withLock { waits += 1 } }

    func waitUntilStartEntered() async {
        await withCheckedContinuation { waiter in
            let alreadyEntered = lock.withLock {
                if starts > 0 { return true }
                startWaiters.append(waiter)
                return false
            }
            if alreadyEntered { waiter.resume() }
        }
    }

    func completeStart() {
        let pending = lock.withLock {
            let pending = continuation
            continuation = nil
            return pending
        }
        pending?.resume()
    }

    func emitFailure(_ error: MicrophoneCaptureError) {
        let (handler, request) = lock.withLock { (failureHandler, latestRequest) }
        handler?(request, error)
    }
}
