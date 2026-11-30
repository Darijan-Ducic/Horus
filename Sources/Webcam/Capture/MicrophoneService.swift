import AVFoundation
import CoreMedia
import Foundation

/// Owns microphone capture independently of screen capture. Construction never opens hardware.
@MainActor
final class MicrophoneService {
    private(set) var isRunning = false
    private(set) var isStarting = false
    private nonisolated let driver: any MicrophoneCaptureDriving
    private let authorizationStatus: @Sendable () -> AVAuthorizationStatus
    private let onFailure: @MainActor @Sendable (Error) -> Void
    private var generation = 0

    init(onSample: @escaping @Sendable (CMSampleBuffer) -> Void,
         onFailure: @escaping @MainActor @Sendable (Error) -> Void = { _ in }) {
        driver = MicrophoneCaptureWorker(onSample: onSample)
        authorizationStatus = { AVCaptureDevice.authorizationStatus(for: .audio) }
        self.onFailure = onFailure
        installFailureHandler()
    }

    /// Separates lifecycle decisions from hardware, so cancellation and permissions are testable.
    init(driver: any MicrophoneCaptureDriving,
         authorizationStatus: @escaping @Sendable () -> AVAuthorizationStatus,
         onFailure: @escaping @MainActor @Sendable (Error) -> Void = { _ in }) {
        self.driver = driver
        self.authorizationStatus = authorizationStatus
        self.onFailure = onFailure
        installFailureHandler()
    }

    deinit { driver.stop() }

    /// Permissions are prepared by recording startup; this method never displays a prompt.
    func start() async throws {
        try Task.checkCancellation()
        guard !isRunning else { return }
        guard !isStarting else { throw MicrophoneCaptureError.alreadyStarting }
        guard authorizationStatus() == .authorized else { throw MicrophoneCaptureError.permission }
        generation += 1
        let request = generation
        isStarting = true
        do {
            try await withTaskCancellationHandler {
                try await driver.start(requestID: request)
            } onCancel: { [driver] in
                driver.cancel(requestID: request)
            }
            try Task.checkCancellation()
            guard generation == request else { throw CancellationError() }
            isStarting = false
            isRunning = true
        } catch {
            driver.cancel(requestID: request)
            if generation == request {
                isStarting = false
                isRunning = false
            }
            throw error
        }
    }

    /// Rejects subsequent callbacks before returning; hardware teardown runs off the main actor.
    func stop() {
        generation += 1
        isStarting = false
        isRunning = false
        driver.stop()
    }

    /// Use when recording teardown must wait until microphone hardware has been released.
    func stopAndWait() async {
        stop()
        await driver.waitForPendingOperations()
    }

    private func installFailureHandler() {
        driver.setFailureHandler { [weak self] request, error in
            Task { @MainActor [weak self] in
                guard let self, self.generation == request,
                      self.isStarting || self.isRunning else { return }
                let wasRunning = self.isRunning
                self.generation += 1
                self.isStarting = false
                self.isRunning = false
                // Startup owns its throwing result; only a committed running session reports
                // an asynchronous failure to the recording owner.
                if wasRunning { self.onFailure(error) }
            }
        }
    }
}

protocol MicrophoneCaptureDriving: AnyObject, Sendable {
    func start(requestID: Int) async throws
    func cancel(requestID: Int)
    func stop()
    func waitForPendingOperations() async
    func setFailureHandler(_ handler: @escaping @Sendable (Int, Error) -> Void)
}

private final class MicrophoneCaptureWorker: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate,
                                              MicrophoneCaptureDriving, @unchecked Sendable {
    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "app.webcam.microphone.session", qos: .userInitiated)
    private let sampleQueue = DispatchQueue(label: "app.webcam.microphone.samples", qos: .userInitiated)
    private let lock = NSLock()
    private let onSample: @Sendable (CMSampleBuffer) -> Void
    private var currentRequest: Int?
    private var firstSampleRequest: Int?
    private var acceptsSamples = false
    private var activeOutput: AVCaptureAudioDataOutput?
    private var selectedDeviceID: String?
    private var isTearingDown = false
    private var failureHandler: (@Sendable (Int, Error) -> Void)?
    private var latestFailure: (request: Int, error: Error)?
    private var observers: [NSObjectProtocol] = []

    init(onSample: @escaping @Sendable (CMSampleBuffer) -> Void) {
        self.onSample = onSample
        super.init()
        let center = NotificationCenter.default
        for name in [AVCaptureSession.runtimeErrorNotification,
                     AVCaptureSession.wasInterruptedNotification,
                     AVCaptureSession.didStopRunningNotification] {
            observers.append(center.addObserver(forName: name, object: session, queue: nil) { [weak self] notification in
                let detail = (notification.userInfo?[AVCaptureSessionErrorKey] as? Error)?.localizedDescription
                guard let self else { return }
                if notification.name == AVCaptureSession.didStopRunningNotification {
                    // An intentional stop's notification may arrive after a later start is queued.
                    self.sessionQueue.async { [weak self] in
                        guard let self, !self.session.isRunning else { return }
                        self.failed(MicrophoneCaptureError.interrupted(detail))
                    }
                } else {
                    self.failed(MicrophoneCaptureError.interrupted(detail))
                }
            })
        }
        observers.append(center.addObserver(forName: AVCaptureDevice.wasDisconnectedNotification,
                                            object: nil, queue: nil) { [weak self] notification in
            guard let self, let device = notification.object as? AVCaptureDevice else { return }
            self.lock.lock()
            let selected = self.selectedDeviceID == device.uniqueID
            self.lock.unlock()
            if selected { self.failed(MicrophoneCaptureError.disconnected) }
        })
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    func start(requestID: Int) async throws {
        try Task.checkCancellation()
        beginRequest(requestID)
        // A cancellation preceding request registration must not be lost.
        try Task.checkCancellation()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            sessionQueue.async { [self] in
                do {
                    guard isCurrent(requestID) else { throw CancellationError() }
                    guard let device = AVCaptureDevice.default(for: .audio) else {
                        throw MicrophoneCaptureError.unavailable
                    }
                    let input = try AVCaptureDeviceInput(device: device)
                    let output = AVCaptureAudioDataOutput()
                    // Native Bluetooth buffers can change planar flags immediately after startup.
                    // Let AVFoundation emit one stable PCM format while retaining capture timestamps.
                    output.audioSettings = [AVFormatIDKey: kAudioFormatLinearPCM,
                        AVSampleRateKey: 48_000.0, AVNumberOfChannelsKey: 1,
                        AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
                        AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false]
                    output.setSampleBufferDelegate(self, queue: sampleQueue)

                    removeCaptureConfiguration()
                    guard isCurrent(requestID) else { throw CancellationError() }
                    session.beginConfiguration()
                    guard session.canAddInput(input) else {
                        session.commitConfiguration()
                        throw MicrophoneCaptureError.configuration
                    }
                    session.addInput(input)
                    guard session.canAddOutput(output) else {
                        session.removeInput(input)
                        session.commitConfiguration()
                        throw MicrophoneCaptureError.configuration
                    }
                    session.addOutput(output)
                    session.commitConfiguration()
                    lock.lock()
                    let shouldStart = currentRequest == requestID
                    if shouldStart {
                        activeOutput = output
                        selectedDeviceID = device.uniqueID
                        acceptsSamples = true
                    }
                    lock.unlock()
                    guard shouldStart else { throw CancellationError() }
                    session.startRunning()
                    guard isCurrent(requestID) else { throw CancellationError() }
                    guard session.isRunning else { throw MicrophoneCaptureError.startFailed }
                    continuation.resume()
                } catch {
                    lock.lock()
                    let failure = latestFailure?.request == requestID ? latestFailure?.error : nil
                    if currentRequest == requestID {
                        currentRequest = nil
                        firstSampleRequest = nil
                        acceptsSamples = false
                        activeOutput = nil
                        selectedDeviceID = nil
                    }
                    lock.unlock()
                    // A later request cannot configure the session until this queue returns.
                    removeCaptureConfiguration()
                    continuation.resume(throwing: failure ?? error)
                }
            }
        }
        // A running AVCaptureSession can precede its first microphone packet by seconds.
        // Recording startup must wait for real PCM rather than treating session state as readiness.
        try await waitForFirstSample(requestID: requestID)
    }

    func stop() {
        lock.lock()
        currentRequest = nil
        firstSampleRequest = nil
        acceptsSamples = false
        activeOutput = nil
        selectedDeviceID = nil
        // Queue teardown before allowing another request to enqueue its start.
        sessionQueue.async { [self] in removeCaptureConfiguration() }
        lock.unlock()
    }

    func cancel(requestID: Int) {
        lock.lock()
        guard currentRequest == requestID else { lock.unlock(); return }
        currentRequest = nil
        firstSampleRequest = nil
        acceptsSamples = false
        activeOutput = nil
        selectedDeviceID = nil
        sessionQueue.async { [self] in removeCaptureConfiguration() }
        lock.unlock()
    }

    func waitForPendingOperations() async {
        await withCheckedContinuation { continuation in
            sessionQueue.async { continuation.resume() }
        }
    }

    func setFailureHandler(_ handler: @escaping @Sendable (Int, Error) -> Void) {
        lock.lock()
        failureHandler = handler
        lock.unlock()
    }

    private func failed(_ error: Error, requestID: Int? = nil) {
        lock.lock()
        guard let request = currentRequest, acceptsSamples, !isTearingDown,
              requestID.map({ $0 == request }) ?? true else { lock.unlock(); return }
        currentRequest = nil
        firstSampleRequest = nil
        acceptsSamples = false
        activeOutput = nil
        selectedDeviceID = nil
        latestFailure = (request, error)
        let handler = failureHandler
        sessionQueue.async { [self] in removeCaptureConfiguration() }
        lock.unlock()
        handler?(request, error)
    }

    private func beginRequest(_ requestID: Int) {
        lock.lock()
        currentRequest = requestID
        firstSampleRequest = nil
        acceptsSamples = false
        latestFailure = nil
        lock.unlock()
    }

    private func isCurrent(_ requestID: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return currentRequest == requestID
    }

    private func waitForFirstSample(requestID: Int) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while true {
            try Task.checkCancellation()
            let status = firstSampleStatus(requestID: requestID)
            if let failure = status.failure { throw failure }
            guard status.isCurrent else { throw CancellationError() }
            if status.isReady { return }
            guard ContinuousClock.now < deadline else { throw MicrophoneCaptureError.noSamples }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private func firstSampleStatus(requestID: Int) -> (isCurrent: Bool, isReady: Bool, failure: Error?) {
        lock.lock()
        defer { lock.unlock() }
        return (currentRequest == requestID, firstSampleRequest == requestID,
                latestFailure?.request == requestID ? latestFailure?.error : nil)
    }

    /// Runs only on sessionQueue, including failed and cancelled starts.
    private func removeCaptureConfiguration() {
        lock.lock()
        isTearingDown = true
        lock.unlock()
        if session.isRunning { session.stopRunning() }
        session.outputs.compactMap { $0 as? AVCaptureAudioDataOutput }
            .forEach { $0.setSampleBufferDelegate(nil, queue: nil) }
        session.beginConfiguration()
        session.outputs.forEach(session.removeOutput)
        session.inputs.forEach(session.removeInput)
        session.commitConfiguration()
        lock.lock()
        isTearingDown = false
        lock.unlock()
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        lock.lock()
        guard acceptsSamples, let request = currentRequest, output === activeOutput else {
            lock.unlock()
            return
        }
        lock.unlock()

        guard CMSampleBufferIsValid(sampleBuffer), CMSampleBufferDataIsReady(sampleBuffer) else { return }
        // AVFoundation timestamps use the capture session's synchronization clock. Convert that
        // clock to the writer's host clock; callback arrival time is never a capture timestamp.
        guard let clock = session.synchronizationClock else {
            failed(MicrophoneCaptureError.clockUnavailable, requestID: request)
            return
        }
        let converted: CMSampleBuffer
        do {
            converted = try MicrophoneSampleTiming.convertToHostClock(sampleBuffer, from: clock)
        } catch {
            failed(error, requestID: request)
            return
        }
        guard CMSampleBufferIsValid(converted), CMSampleBufferDataIsReady(converted),
              CMSampleBufferGetNumSamples(converted) > 0,
              let description = CMSampleBufferGetFormatDescription(converted),
              let format = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee,
              format.mFormatID == kAudioFormatLinearPCM,
              format.mSampleRate.isFinite, format.mSampleRate > 0,
              format.mChannelsPerFrame > 0 else { return }

        lock.lock()
        defer { lock.unlock() }
        guard acceptsSamples, currentRequest == request, output === activeOutput else { return }
        // Quiet PCM is ready too; readiness never depends on voice activity or sample values.
        firstSampleRequest = request
        // The gate stays locked while forwarding; stop() cannot leave a later callback behind it.
        onSample(converted)
    }
}

enum MicrophoneCaptureError: LocalizedError, Equatable {
    case alreadyStarting, permission, unavailable, configuration, startFailed, noSamples, clockUnavailable
    case interrupted(String?), disconnected

    var errorDescription: String? {
        switch self {
        case .alreadyStarting: return "The microphone is already starting."
        case .permission: return "Allow Horus in System Settings → Privacy & Security → Microphone."
        case .unavailable: return "No microphone is available. Connect a microphone and try again."
        case .configuration: return "The microphone could not be configured. Try reconnecting it."
        case .startFailed: return "The microphone could not start. Close other apps using it and try again."
        case .noSamples: return "The microphone did not provide audio. Reconnect it and try recording again."
        case .clockUnavailable: return "The microphone's timing could not be read. Try recording again."
        case .interrupted(let detail):
            return "The microphone stopped unexpectedly. " + (detail ?? "Reconnect it and try recording again.")
        case .disconnected: return "The microphone was disconnected. Reconnect it and try recording again."
        }
    }
}
