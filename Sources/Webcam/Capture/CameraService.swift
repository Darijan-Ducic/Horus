import AVFoundation
import Combine
import CoreVideo
import Foundation

/// Owns the live camera. Constructing this object never opens camera hardware.
@MainActor
final class CameraService: ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var isStarting = false
    @Published var errorMessage: String?

    let session: AVCaptureSession
    private nonisolated let worker: CameraWorker
    private var generation = 0

    init() {
        let session = AVCaptureSession()
        self.session = session
        worker = CameraWorker(session: session)
        worker.onInterruption = { [weak self] request, message in
            Task { @MainActor [weak self] in
                guard let self, self.generation == request, self.isRunning || self.isStarting else { return }
                self.generation += 1
                self.isRunning = false
                self.isStarting = false
                self.errorMessage = message
                self.worker.stop()
            }
        }
    }

    /// Permission preparation never configures a session or opens camera hardware.
    func requestPermissionIfNeeded() async -> Bool {
        let request = generation
        guard !Task.isCancelled else { return false }
        let authorized: Bool
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: authorized = true
        case .notDetermined: authorized = await AVCaptureDevice.requestAccess(for: .video)
        default: authorized = false
        }
        guard !Task.isCancelled, generation == request else { return false }
        if !authorized {
            errorMessage = "Allow Horus in System Settings → Privacy & Security → Camera."
        }
        return authorized
    }

    func start(deviceID: String? = nil) async {
        guard !isStarting, !isRunning else { return }
        generation += 1
        let request = generation
        isStarting = true
        errorMessage = nil

        let authorized = await requestPermissionIfNeeded()
        guard generation == request else { return }
        guard authorized else { isStarting = false; return }

        let result = await worker.start(deviceID: deviceID, requestID: request)
        guard generation == request else {
            return
        }
        isStarting = false
        switch result {
        case .success: isRunning = true
        case .failure(let error): errorMessage = error.localizedDescription
        }
    }

    func stop() {
        generation += 1
        isStarting = false
        isRunning = false
        // Clear synchronously so a stopped camera can never leave a frozen overlay.
        worker.clearFrame()
        worker.stop()
    }

    func waitForFirstFrame() async throws {
        let request = generation
        let deadline = ContinuousClock.now.advanced(by: .seconds(8))
        while true {
            try Task.checkCancellation()
            guard generation == request else { throw CancellationError() }
            guard isRunning else { throw CameraError.configuration }
            if latestPixelBuffer() != nil { return }
            guard ContinuousClock.now < deadline else { throw CameraError.configuration }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    nonisolated func latestPixelBuffer() -> CVPixelBuffer? {
        worker.latestPixelBuffer()
    }

    #if DEBUG
    nonisolated func installFrameForTesting(_ frame: CVPixelBuffer) {
        worker.installFrameForTesting(frame)
    }
    #endif
}

private final class CameraWorker: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    var onInterruption: ((Int, String) -> Void)?
    private let session: AVCaptureSession
    private let sessionQueue = DispatchQueue(label: "app.webcam.camera.session")
    private let frameQueue = DispatchQueue(label: "app.webcam.camera.frames", qos: .userInteractive)
    private let lock = NSLock()
    private var frame: CVPixelBuffer?
    private var acceptsFrames = false
    private var generation = 0
    private var intendedRunning = false
    private var stoppingSession = false
    private var serviceRequest = 0
    private var selectedDeviceID: String?
    private var observers: [NSObjectProtocol] = []

    init(session: AVCaptureSession) {
        self.session = session
        super.init()
        let center = NotificationCenter.default
        for name in [AVCaptureSession.runtimeErrorNotification, AVCaptureSession.wasInterruptedNotification,
                     AVCaptureSession.didStopRunningNotification] {
            observers.append(center.addObserver(forName: name, object: session, queue: nil) { [weak self] notification in
                let detail = (notification.userInfo?[AVCaptureSessionErrorKey] as? Error)?.localizedDescription
                self?.interrupted(message: "The camera stopped unexpectedly. " + (detail ?? "Reconnect it and try turning Horus on again."))
            })
        }
        observers.append(center.addObserver(forName: AVCaptureDevice.wasDisconnectedNotification, object: nil, queue: nil) { [weak self] notification in
            guard let self, let device = notification.object as? AVCaptureDevice else { return }
            self.lock.lock()
            let selected = self.selectedDeviceID == device.uniqueID
            self.lock.unlock()
            if selected { self.interrupted(message: "The camera was disconnected. Reconnect it and try turning Horus on again.") }
        })
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    func start(deviceID: String?, requestID: Int) async -> Result<Void, Error> {
        let request = beginRequest(serviceRequest: requestID)
        return await withCheckedContinuation { continuation in
            sessionQueue.async { [self] in
                do {
                    guard isCurrent(request) else { throw CancellationError() }
                    let device: AVCaptureDevice?
                    if let deviceID {
                        let discovery = AVCaptureDevice.DiscoverySession(
                            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
                            mediaType: .video,
                            position: .unspecified
                        )
                        device = discovery.devices.first { $0.uniqueID == deviceID }
                    } else {
                        device = AVCaptureDevice.default(for: .video)
                    }
                    guard let device else {
                        throw CameraError.unavailable
                    }
                    lock.lock()
                    selectedDeviceID = device.uniqueID
                    lock.unlock()
                    let input = try AVCaptureDeviceInput(device: device)
                    let output = AVCaptureVideoDataOutput()
                    output.alwaysDiscardsLateVideoFrames = true
                    output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
                    output.setSampleBufferDelegate(self, queue: frameQueue)

                    session.beginConfiguration()
                    session.inputs.forEach(session.removeInput)
                    session.outputs.forEach(session.removeOutput)
                    if session.canSetSessionPreset(.high) { session.sessionPreset = .high }
                    guard session.canAddInput(input), session.canAddOutput(output) else {
                        session.commitConfiguration()
                        throw CameraError.configuration
                    }
                    session.addInput(input)
                    session.addOutput(output)
                    if let connection = output.connection(with: .video), connection.isVideoMirroringSupported {
                        // The compositor mirrors explicitly, matching the preview's mirrored connection.
                        connection.automaticallyAdjustsVideoMirroring = false
                        connection.isVideoMirrored = false
                    }
                    session.commitConfiguration()
                    lock.lock()
                    frame = nil
                    acceptsFrames = generation == request
                    lock.unlock()
                    guard isCurrent(request) else { throw CancellationError() }
                    session.startRunning()
                    guard session.isRunning else { throw CameraError.configuration }
                    continuation.resume(returning: .success(()))
                } catch {
                    clearFrame()
                    lock.lock()
                    if generation == request {
                        intendedRunning = false
                        selectedDeviceID = nil
                    }
                    lock.unlock()
                    continuation.resume(returning: .failure(error))
                }
            }
        }
    }

    func stop() {
        lock.lock()
        generation += 1
        acceptsFrames = false
        intendedRunning = false
        selectedDeviceID = nil
        frame = nil
        lock.unlock()
        sessionQueue.async { [self] in
            // A new start request may already be queued. Suppress the old session's normal
            // stop notifications without invalidating that newer request.
            lock.lock()
            stoppingSession = true
            lock.unlock()
            if session.isRunning { session.stopRunning() }
            session.beginConfiguration()
            session.inputs.forEach(session.removeInput)
            session.outputs.forEach(session.removeOutput)
            session.commitConfiguration()
            clearFrame()
            lock.lock()
            stoppingSession = false
            lock.unlock()
        }
    }

    private func beginRequest(serviceRequest: Int) -> Int {
        lock.lock()
        defer { lock.unlock() }
        generation += 1
        intendedRunning = true
        self.serviceRequest = serviceRequest
        return generation
    }

    private func interrupted(message: String) {
        lock.lock()
        guard intendedRunning, !stoppingSession else { lock.unlock(); return }
        intendedRunning = false
        acceptsFrames = false
        frame = nil
        generation += 1
        let request = serviceRequest
        lock.unlock()
        onInterruption?(request, message)
    }

    private func isCurrent(_ request: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return request == generation
    }

    func clearFrame() {
        lock.lock()
        acceptsFrames = false
        frame = nil
        lock.unlock()
    }

    func latestPixelBuffer() -> CVPixelBuffer? {
        lock.lock()
        defer { lock.unlock() }
        return acceptsFrames ? frame : nil
    }

    #if DEBUG
    func installFrameForTesting(_ buffer: CVPixelBuffer) {
        lock.lock()
        frame = buffer
        acceptsFrames = true
        lock.unlock()
    }
    #endif

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lock.lock()
        if acceptsFrames { frame = buffer }
        lock.unlock()
    }
}

private enum CameraError: LocalizedError {
    case unavailable, configuration

    var errorDescription: String? {
        switch self {
        case .unavailable: return "No camera is available. Connect a camera and try again."
        case .configuration: return "The camera could not start. Close other apps using it and try again."
        }
    }
}
