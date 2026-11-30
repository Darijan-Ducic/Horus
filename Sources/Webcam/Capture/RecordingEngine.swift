import AppKit
import AVFoundation
import Combine
import CoreImage
import ScreenCaptureKit

enum CameraShape: String, CaseIterable, Identifiable {
    case rounded
    case circle
    var id: String { rawValue }
}

@MainActor
final class RecordingEngine: ObservableObject {
    enum State: Equatable { case idle, starting, recording, stopping }

    @Published private(set) var state: State = .idle
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var audioUpdateInProgress = false
    @Published private(set) var microphoneEnabled = false
    @Published private(set) var systemAudioEnabled = false
    @Published var errorMessage: String?
    var onCaptureStopped: (() -> Void)?
    var onFinished: ((URL) -> Void)?
    let cameraEffect = CameraEffectState()

    private var stream: SCStream?
    private var configuration: SCStreamConfiguration?
    private var recorder: MovieRecorder?
    private var microphoneCapture: MicrophoneService?
    private var clock: Timer?
    private var startedAt: Date?
    private var runID: UUID?
    private var failureMessage: String?
    private var microphoneGain: Double = 1
    private var systemGain: Double = 1
    private var latestOverlayRect: CGRect = .zero
    private var latestOverlayShape: CameraShape = .circle
    private var latestCameraEnabled = true
    private var capturePrepared = false

    /// Resolve prompts before the countdown; start also rechecks access in case it changed.
    func preparePermissions(microphone: Bool) async throws {
        try Task.checkCancellation()
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            throw RecordingError.screenPermission
        }
        try Task.checkCancellation()
        if microphone {
            let authorized: Bool
            switch AVCaptureDevice.authorizationStatus(for: .audio) {
            case .authorized: authorized = true
            case .notDetermined: authorized = await AVCaptureDevice.requestAccess(for: .audio)
            default: authorized = false
            }
            try Task.checkCancellation()
            guard authorized else { throw RecordingError.microphonePermission }
        }
    }

    func prepare(displayID: CGDirectDisplayID, camera: CameraService, overlayRect: CGRect,
               shape: CameraShape, microphone: Bool, systemAudio: Bool,
               microphoneGain: Double = 1, systemGain: Double = 1,
               cameraEnabled: Bool = true) async throws {
        guard state == .idle else { throw RecordingError.alreadyRecording }
        guard !audioUpdateInProgress else { throw RecordingError.audioUpdateBusy }
        let id = UUID()
        runID = id
        state = .starting
        capturePrepared = false
        errorMessage = nil
        failureMessage = nil
        elapsed = 0
        self.microphoneGain = AudioGain.clamped(microphoneGain)
        self.systemGain = AudioGain.clamped(systemGain)
        microphoneEnabled = microphone
        systemAudioEnabled = systemAudio
        latestOverlayRect = overlayRect
        latestOverlayShape = shape
        latestCameraEnabled = cameraEnabled
        cameraEffect.reset()

        do {
            try checkStart(id)
            try await preparePermissions(microphone: microphone)
            try checkStart(id)
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            try checkStart(id)
            guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
                throw RecordingError.displayUnavailable
            }

            // The visible app and floating preview are excluded; the camera is composited below.
            let ownApplications = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
            let filter = SCContentFilter(display: display, excludingApplications: ownApplications, exceptingWindows: [])
            let config = SCStreamConfiguration()
            // A scaled Retina mode's CGDisplayPixelsWide can be its logical width.
            // ScreenCaptureKit supplies the actual content-to-pixel scale.
            let mode = CGDisplayCopyDisplayMode(displayID)
            let fallbackSize = CGSize(width: mode?.pixelWidth ?? CGDisplayPixelsWide(displayID),
                                      height: mode?.pixelHeight ?? CGDisplayPixelsHigh(displayID))
            let outputSize = VideoRecordingQuality.resolution(points: filter.contentRect.size,
                pixelScale: CGFloat(filter.pointPixelScale), fallbackPixelSize: fallbackSize)
            config.width = Int(outputSize.width)
            config.height = Int(outputSize.height)
            config.minimumFrameInterval = VideoRecordingQuality.frameDuration
            config.queueDepth = 5
            config.pixelFormat = kCVPixelFormatType_32BGRA
            config.colorSpaceName = CGColorSpace.sRGB
            config.showsCursor = true
            config.capturesAudio = systemAudio
            config.excludesCurrentProcessAudio = true
            config.sampleRate = 48_000
            config.channelCount = 2
            // A dedicated AVFoundation session owns microphone input, including Bluetooth headsets.
            config.captureMicrophone = false

            let movie = try MovieRecorder(width: config.width, height: config.height, camera: camera,
                                          rect: latestOverlayRect, shape: latestOverlayShape,
                                          microphone: true, systemAudio: true,
                                          microphoneGain: self.microphoneGain, systemGain: self.systemGain,
                                          cameraEnabled: latestCameraEnabled,
                                          cameraEffectState: cameraEffect)
            movie.setAudioEnabled(microphone: microphone, systemAudio: systemAudio)
            movie.onFailure = { [weak self] error in
                Task { @MainActor [weak self] in
                    guard let self, self.runID == id, self.state != .idle else { return }
                    self.failureMessage = error.localizedDescription
                    // Startup owns its cleanup until startCapture returns; never finish and cancel
                    // the same writer concurrently when a stream fails during setup.
                    if self.state == .recording { await self.stop() }
                }
            }
            let capture = SCStream(filter: filter, configuration: config, delegate: movie)
            try capture.addStreamOutput(movie, type: .screen, sampleHandlerQueue: movie.queue)
            // Mac Audio stays on ScreenCaptureKit; microphone PCM has exactly one owner.
            try capture.addStreamOutput(movie, type: .audio, sampleHandlerQueue: movie.queue)
            let microphoneSource = MicrophoneService(onSample: { [weak movie] buffer in
                movie?.acceptMicrophoneFrame(buffer)
            }, onFailure: { [weak self, weak movie] error in
                guard let self, self.runID == id,
                      self.state == .starting || (self.state == .recording && self.microphoneEnabled) else { return }
                // Delivery is synchronous on MainActor after the service's generation check.
                // A failed live enable rolls back without ending the existing recording.
                movie?.microphoneCaptureFailed(error)
            })
            recorder = movie
            microphoneCapture = microphoneSource
            stream = capture
            configuration = config
            try await capture.startCapture()
            try checkStart(id)
            if microphone {
                try await microphoneSource.start()
                try checkStart(id)
            }
            try await movie.waitForFirstScreenFrame()
            try checkStart(id)
            capturePrepared = true
        } catch {
            if runID == id {
                clock?.invalidate()
                clock = nil
                let microphoneSource = microphoneCapture
                microphoneSource?.stop()
                if let stream { try? await stream.stopCapture() }
                await microphoneSource?.stopAndWait()
                await recorder?.cancel()
                stream = nil
                configuration = nil
                recorder = nil
                microphoneCapture = nil
                capturePrepared = false
                state = .idle
                runID = nil
                if !(error is CancellationError) { errorMessage = error.localizedDescription }
            }
            throw error
        }
    }

    /// All asynchronous capture setup is complete before the visible countdown ends.
    func beginRecording() throws {
        guard let id = runID, let recorder, capturePrepared else { throw RecordingError.audioTransition }
        try checkStart(id)
        if microphoneEnabled, microphoneCapture?.isRunning != true { throw MicrophoneCaptureError.startFailed }
        recorder.begin()
        startedAt = Date()
        state = .recording
        clock = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let startedAt = self.startedAt, self.state == .recording else { return }
                self.elapsed = Date().timeIntervalSince(startedAt)
            }
        }
    }

    /// Rectangle uses normalized bottom-left display coordinates.
    func updateOverlay(rect: CGRect, shape: CameraShape) {
        latestOverlayRect = rect
        latestOverlayShape = shape
        recorder?.updateOverlay(rect: rect, shape: shape)
    }

    /// Camera visibility is independent of capture permissions and the camera's latest frame.
    func setCameraEnabled(_ enabled: Bool) {
        latestCameraEnabled = enabled
        recorder?.setCameraEnabled(enabled)
    }

    func updateAudioGains(microphone: Double, system: Double) {
        microphoneGain = AudioGain.clamped(microphone)
        systemGain = AudioGain.clamped(system)
        recorder?.updateAudioGains(microphone: microphoneGain, system: systemGain)
    }

    /// Idle updates are preferences only. Live changes retain both writer inputs and output routes.
    func setAudioEnabled(microphone: Bool, systemAudio: Bool) async throws {
        guard !audioUpdateInProgress else { throw RecordingError.audioUpdateBusy }
        if state == .idle {
            microphoneEnabled = microphone
            systemAudioEnabled = systemAudio
            return
        }
        guard state == .recording, let capture = stream, let config = configuration,
              let movie = recorder, let microphoneSource = microphoneCapture,
              let id = runID else { throw RecordingError.audioTransition }
        guard microphone != microphoneEnabled || systemAudio != systemAudioEnabled else { return }
        let previousMicrophone = microphoneEnabled
        let previousSystemAudio = systemAudioEnabled
        audioUpdateInProgress = true
        defer { audioUpdateInProgress = false }
        // Disable immediately, including callbacks already queued by ScreenCaptureKit. New sources
        // stay gated until permission and the capture configuration update both succeed.
        movie.setAudioEnabled(microphone: previousMicrophone && microphone,
                              systemAudio: previousSystemAudio && systemAudio)
        do {
            if microphone && !previousMicrophone {
                let authorized: Bool
                switch AVCaptureDevice.authorizationStatus(for: .audio) {
                case .authorized: authorized = true
                case .notDetermined: authorized = await AVCaptureDevice.requestAccess(for: .audio)
                default: authorized = false
                }
                guard authorized else { throw RecordingError.microphonePermission }
            }
            try checkAudioUpdate(id)
            if microphone && !previousMicrophone {
                try await microphoneSource.start()
                try checkAudioUpdate(id)
            }
            if systemAudio != previousSystemAudio {
                config.capturesAudio = systemAudio
                try await capture.updateConfiguration(config)
            }
            try checkAudioUpdate(id)
            if microphone && !microphoneSource.isRunning { throw MicrophoneCaptureError.startFailed }
            if !microphone { microphoneSource.stop() }
            microphoneEnabled = microphone
            systemAudioEnabled = systemAudio
            movie.setAudioEnabled(microphone: microphone, systemAudio: systemAudio)
        } catch {
            if microphone && !previousMicrophone { await microphoneSource.stopAndWait() }
            config.capturesAudio = previousSystemAudio
            if runID == id, state == .recording {
                movie.setAudioEnabled(microphone: previousMicrophone, systemAudio: previousSystemAudio)
            }
            throw error
        }
    }

    func stop() async {
        guard state != .idle, state != .stopping else { return }
        let id = runID
        let wasPreparing = state == .starting
        state = .stopping
        clock?.invalidate()
        clock = nil
        if let startedAt { elapsed = Date().timeIntervalSince(startedAt) }
        // Retain the stop-time camera image before releasing hardware. Draining the stream
        // and exporting audio may take longer, but neither needs a running camera session.
        if !wasPreparing { await recorder?.pausePreservingCamera() }
        guard runID == id else { return }
        let microphoneSource = microphoneCapture
        microphoneSource?.stop()
        onCaptureStopped?()
        await microphoneSource?.stopAndWait()
        guard runID == id else { return }
        if let stream {
            do { try await stream.stopCapture() }
            catch { if failureMessage == nil { failureMessage = error.localizedDescription } }
        }
        if wasPreparing { await recorder?.cancel() }
        let result = wasPreparing ? nil : await recorder?.finish()
        let savingWarning = recorder?.warningMessage
        guard runID == id else { return }
        stream = nil
        configuration = nil
        recorder = nil
        microphoneCapture = nil
        capturePrepared = false
        cameraEffect.reset()
        startedAt = nil
        runID = nil
        state = .idle

        switch result {
        case .success(let url):
            errorMessage = savingWarning
            if let failureMessage {
                errorMessage = "Recording stopped unexpectedly: \(failureMessage) The captured video was saved."
                    + (savingWarning.map { " \($0)" } ?? "")
            }
            onFinished?(url)
        case .failure(let error):
            errorMessage = failureMessage ?? error.localizedDescription
        case nil:
            errorMessage = failureMessage
        }
        failureMessage = nil
    }

    private func checkStart(_ id: UUID) throws {
        guard !Task.isCancelled, runID == id, state == .starting else { throw CancellationError() }
        if let failureMessage { throw RecordingError.captureFailed(failureMessage) }
    }

    private func checkAudioUpdate(_ id: UUID) throws {
        guard !Task.isCancelled, runID == id, state == .recording else { throw CancellationError() }
    }
}

/// All stream and writer work runs on one queue; no writer or camera work blocks the UI.
final class MovieRecorder: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "app.webcam.movie", qos: .userInitiated)
    var onFailure: ((Error) -> Void)?
    private(set) var warningMessage: String?
    #if DEBUG
    var audioExportFailureForTesting: Error?
    var videoReadinessForTesting: (() -> Bool)?
    var finalVideoReadinessForTesting: (() -> Bool)?
    private var encodedVideoFrameCount = 0
    #endif

    private let writer: AVAssetWriter
    private let videoInput: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let systemInput: AVAssetWriterInput?
    private let microphoneInput: AVAssetWriterInput?
    private let camera: CameraService
    private let cameraFrameProvider: () -> CVPixelBuffer?
    private let cameraEffectState: CameraEffectState?
    private let ringRenderer = CameraRingRenderer()
    private var voiceEnvelope = VoiceActivityEnvelope()
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private let bounds: CGRect
    private let temporaryURL: URL
    private let finalURL: URL
    private let mixAudio: Bool
    private var rect: CGRect
    private var shape: CameraShape
    private var screen: CVPixelBuffer?
    private var stoppedCameraFrame: CVPixelBuffer?
    private var timer: DispatchSourceTimer?
    private var hasStarted = false
    private var active = false
    private var finishing = false
    private var sessionStart = CMTime.invalid
    private var latestVideoTime = CMTime.invalid
    private var requestedStopTime = CMTime.invalid
    private var latestSystemTime = CMTime.invalid
    private var latestMicrophoneTime = CMTime.invalid
    private var latestSystemEnd = CMTime.invalid
    private var latestMicrophoneEnd = CMTime.invalid
    private var systemFormat: CMAudioFormatDescription?
    private var microphoneFormat: CMAudioFormatDescription?
    private var microphoneGain: Double
    private var systemGain: Double
    private let audioEnableLock = NSLock()
    private var microphoneEnabled: Bool
    private var microphoneGeneration: UInt64 = 0
    private var systemAudioEnabled: Bool
    // Protected by audioEnableLock, alongside the microphone gate.
    private var effectRunning = true
    private let cameraEnableLock = NSLock()
    private var cameraEnabled: Bool
    private var startClock: DispatchTime?
    private var firstFailure: Error?
    private struct CameraMaskKey: Equatable {
        let shape: CameraShape
        let target: CGRect
    }
    private var maskKey: CameraMaskKey?
    private var maskImage: CIImage?
    private static let frameDuration = VideoRecordingQuality.frameDuration

    init(width: Int, height: Int, camera: CameraService, rect: CGRect, shape: CameraShape,
         microphone: Bool, systemAudio: Bool, microphoneGain: Double = 1, systemGain: Double = 1,
         outputDirectory: URL? = nil,
         cameraFrameProvider: (() -> CVPixelBuffer?)? = nil,
         cameraEnabled: Bool = true, cameraEffectState: CameraEffectState? = nil) throws {
        self.camera = camera
        self.cameraFrameProvider = cameraFrameProvider ?? { camera.latestPixelBuffer() }
        self.cameraEnabled = cameraEnabled
        self.cameraEffectState = cameraEffectState
        cameraEffectState?.reset()
        cameraEffectState?.setVisibilityEnabled(microphone && cameraEnabled)
        self.rect = Self.clamped(rect)
        self.shape = shape
        self.microphoneGain = AudioGain.clamped(microphoneGain)
        self.systemGain = AudioGain.clamped(systemGain)
        microphoneEnabled = microphone
        systemAudioEnabled = systemAudio
        bounds = CGRect(x: 0, y: 0, width: width, height: height)
        mixAudio = microphone && systemAudio
        let downloads = try outputDirectory ?? FileManager.default.url(for: .downloadsDirectory, in: .userDomainMask,
                                                                        appropriateFor: nil, create: true)
        let date = DateFormatter()
        date.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let basename = "Horus \(date.string(from: Date())) \(UUID().uuidString.prefix(4))"
        finalURL = downloads.appendingPathComponent(basename).appendingPathExtension("mp4")
        temporaryURL = downloads.appendingPathComponent(".\(basename)-recording").appendingPathExtension("mp4")
        writer = try AVAssetWriter(outputURL: temporaryURL, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: VideoRecordingQuality.bitrate(width: width, height: height),
                AVVideoExpectedSourceFrameRateKey: VideoRecordingQuality.targetFPS,
                AVVideoMaxKeyFrameIntervalKey: VideoRecordingQuality.maximumKeyFrameInterval,
                AVVideoMaxKeyFrameIntervalDurationKey: VideoRecordingQuality.maximumKeyFrameIntervalDuration,
                AVVideoAllowFrameReorderingKey: false,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
            ],
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
            ]
        ])
        videoInput.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoInput, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:]
        ])
        systemInput = systemAudio ? Self.audioInput() : nil
        microphoneInput = microphone ? Self.audioInput() : nil
        super.init()
        for input in [videoInput, systemInput, microphoneInput].compactMap({ $0 }) {
            guard writer.canAdd(input) else { throw RecordingError.writerSetup }
            writer.add(input)
        }
    }

    func begin() {
        queue.async { [self] in
            guard !finishing else { return }
            active = true
            updateEffectVisibility(running: true)
            startClock = .now()
            let clock = DispatchSource.makeTimerSource(queue: queue)
            clock.schedule(deadline: .now(), repeating: 1.0 / Double(VideoRecordingQuality.targetFPS),
                           leeway: .milliseconds(1))
            clock.setEventHandler { [weak self] in self?.tick() }
            timer = clock
            clock.resume()
        }
    }

    func waitForFirstScreenFrame() async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(8))
        while true {
            try Task.checkCancellation()
            let result: Result<Bool, Error> = await withCheckedContinuation { continuation in
                queue.async { [self] in
                    if let firstFailure { continuation.resume(returning: .failure(firstFailure)) }
                    else if finishing { continuation.resume(returning: .failure(CancellationError())) }
                    else { continuation.resume(returning: .success(screen != nil)) }
                }
            }
            if try result.get() { return }
            guard ContinuousClock.now < deadline else { throw RecordingError.noFrames }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    /// Also provides a hardware-free seam for verifying MP4 output with synthetic frames.
    func acceptScreenFrame(_ buffer: CVPixelBuffer) {
        queue.async { [self] in
            guard !finishing else { return }
            screen = buffer
        }
    }

    #if DEBUG
    /// Read on the writer queue so tests can observe completed renders without assuming startup speed.
    func videoFrameCountForTesting() async -> Int {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                continuation.resume(returning: encodedVideoFrameCount)
            }
        }
    }

    func acceptAudioFrameForTesting(_ buffer: CMSampleBuffer, microphone: Bool) {
        if microphone {
            acceptMicrophoneFrame(buffer)
            return
        }
        queue.async { [self] in
            appendAudio(buffer, to: systemInput, gain: systemGain, microphone: false,
                        lastTime: &latestSystemTime, endTime: &latestSystemEnd, format: &systemFormat)
        }
    }
    #endif

    /// Direct microphone callbacks enter the same serial writer path as screen/system buffers.
    func acceptMicrophoneFrame(_ buffer: CMSampleBuffer) {
        guard CMSampleBufferIsValid(buffer), CMSampleBufferDataIsReady(buffer) else { return }
        audioEnableLock.lock()
        let generation = microphoneGeneration
        audioEnableLock.unlock()
        queue.async { [self] in
            audioEnableLock.lock()
            let current = microphoneGeneration == generation
            audioEnableLock.unlock()
            guard current else { return }
            appendAudio(buffer, to: microphoneInput, gain: microphoneGain, microphone: true,
                        lastTime: &latestMicrophoneTime, endTime: &latestMicrophoneEnd, format: &microphoneFormat)
        }
    }

    func microphoneCaptureFailed(_ error: Error) {
        queue.async { [weak self] in self?.fail(error) }
    }

    func updateOverlay(rect: CGRect, shape: CameraShape) {
        queue.async { [self] in
            self.rect = Self.clamped(rect)
            self.shape = shape
        }
    }

    func updateAudioGains(microphone: Double, system: Double) {
        queue.async { [self] in
            microphoneGain = AudioGain.clamped(microphone)
            systemGain = AudioGain.clamped(system)
            if microphoneGain == 0 { voiceEnvelope.reset(); cameraEffectState?.publish(.quiet) }
        }
    }

    /// A synchronous gate keeps already-queued capture callbacks silent as soon as a switch is off.
    func setAudioEnabled(microphone: Bool, systemAudio: Bool) {
        audioEnableLock.lock()
        if microphoneEnabled != microphone { microphoneGeneration &+= 1 }
        microphoneEnabled = microphone
        systemAudioEnabled = systemAudio
        cameraEffectState?.setVisibilityEnabled(effectRunning && microphone && cameraIsEnabled())
        audioEnableLock.unlock()
        if !microphone {
            queue.async { [self] in voiceEnvelope.reset() }
        }
    }

    /// Change the gate synchronously so already-queued renders honor Off, even with a stale frame.
    func setCameraEnabled(_ enabled: Bool) {
        cameraEnableLock.lock()
        cameraEnabled = enabled
        cameraEnableLock.unlock()
        updateEffectVisibility()
        if !enabled {
            queue.async { [self] in voiceEnvelope.reset() }
        }
    }

    private func updateEffectVisibility(running: Bool? = nil) {
        audioEnableLock.lock()
        defer { audioEnableLock.unlock() }
        if let running { effectRunning = running }
        cameraEffectState?.setVisibilityEnabled(effectRunning && microphoneEnabled && cameraIsEnabled())
    }

    private func cameraIsEnabled() -> Bool {
        cameraEnableLock.lock()
        defer { cameraEnableLock.unlock() }
        return cameraEnabled
    }

    private func enabledGain(_ gain: Double, microphone: Bool) -> Double {
        audioEnableLock.lock()
        defer { audioEnableLock.unlock() }
        return (microphone ? microphoneEnabled : systemAudioEnabled) ? gain : 0
    }

    func pause() {
        queue.async { [self] in pauseOnQueue() }
    }

    /// Returns only after the renderer is paused and the camera image needed by final drain
    /// is retained. The camera service can then clear its frame and release capture hardware.
    func pausePreservingCamera() async {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                pauseOnQueue()
                continuation.resume()
            }
        }
    }

    private func pauseOnQueue() {
        // One last image extends the video to the actual stop time, including a static screen.
        // Retain only the camera buffer; the existing screen buffer and writer pool are reused.
        if active {
            stoppedCameraFrame = cameraIsEnabled() ? cameraFrameProvider() : nil
            let time = CMClockGetTime(CMClockGetHostTimeClock())
            requestedStopTime = time
            render(at: time)
            appendMutedSilence(until: time)
        }
        active = false
        updateEffectVisibility(running: false)
        timer?.cancel()
        timer = nil
    }

    func cancel() async {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                active = false
                finishing = true
                timer?.cancel()
                timer = nil
                stoppedCameraFrame = nil
                writer.cancelWriting()
                updateEffectVisibility(running: false)
                voiceEnvelope.reset()
                try? FileManager.default.removeItem(at: temporaryURL)
                cleanupScratchFiles()
                continuation.resume()
            }
        }
    }

    func finish() async -> Result<URL, Error> {
        defer { cleanupScratchFiles(); cameraEffectState?.reset() }
        let writing: Result<Void, Error> = await withCheckedContinuation { continuation in
            queue.async { [self] in
                if active {
                    stoppedCameraFrame = cameraIsEnabled() ? cameraFrameProvider() : nil
                }
                active = false
                updateEffectVisibility(running: false)
                finishing = true
                timer?.cancel()
                timer = nil
                guard hasStarted, latestVideoTime.isNumeric else {
                    stoppedCameraFrame = nil
                    writer.cancelWriting()
                    continuation.resume(returning: .failure(firstFailure ?? RecordingError.noFrames))
                    return
                }
                guard writer.status == .writing else {
                    stoppedCameraFrame = nil
                    continuation.resume(returning: .failure(writer.error ?? firstFailure ?? RecordingError.writerFailed))
                    return
                }
                // endSession alone cannot extend the video track after dropped frames.
                // Drain one final image at the real stop time before finishing inputs.
                drainFinalFrame(deadline: .now() + .seconds(3)) { [self] in
                    screen = nil
                    stoppedCameraFrame = nil
                    guard writer.status == .writing else {
                        continuation.resume(returning: .failure(writer.error ?? RecordingError.writerFailed))
                        return
                    }
                    let lastFrameEnd = CMTimeAdd(latestVideoTime, Self.frameDuration)
                    let stopTime = requestedStopTime.isNumeric ? requestedStopTime : lastFrameEnd
                    writer.endSession(atSourceTime: CMTimeMaximum(lastFrameEnd, stopTime))
                    videoInput.markAsFinished()
                    systemInput?.markAsFinished()
                    microphoneInput?.markAsFinished()
                    writer.finishWriting { [self] in
                        if writer.status == .completed {
                            continuation.resume(returning: .success(()))
                        } else {
                            continuation.resume(returning: .failure(writer.error ?? RecordingError.writerFailed))
                        }
                    }
                }
            }
        }
        do { try writing.get() }
        catch {
            try? FileManager.default.removeItem(at: temporaryURL)
            return .failure(error)
        }
        // A completed source is valuable user data. A failed mix or rename must never delete it.
        do {
            if mixAudio { try await exportMixedAudio() }
            else { try FileManager.default.moveItem(at: temporaryURL, to: finalURL) }
            return .success(finalURL)
        } catch {
            warningMessage = mixAudio
                ? "The video was saved, but Microphone and Mac Audio could not be combined. The two audio tracks remain separate."
                : "The video was saved with a temporary filename."
            do {
                if FileManager.default.fileExists(atPath: finalURL.path) {
                    try FileManager.default.removeItem(at: finalURL)
                }
                try FileManager.default.moveItem(at: temporaryURL, to: finalURL)
                return .success(finalURL)
            } catch {
                // Keep the recoverable original even if Downloads cannot accept a rename.
                if FileManager.default.fileExists(atPath: temporaryURL.path) {
                    warningMessage = "The video was preserved in \(temporaryURL.lastPathComponent). Saving could not be completed: \(error.localizedDescription)"
                    return .success(temporaryURL)
                }
                return .failure(error)
            }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard !finishing, CMSampleBufferIsValid(sampleBuffer) else { return }
        switch type {
        case .screen:
            guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
                  let status = attachments.first?[.status] as? Int,
                  status == SCFrameStatus.complete.rawValue,
                  let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
            screen = buffer
        case .audio:
            appendAudio(sampleBuffer, to: systemInput, gain: systemGain, microphone: false,
                        lastTime: &latestSystemTime, endTime: &latestSystemEnd, format: &systemFormat)
        case .microphone:
            // MicrophoneService is the sole source; never duplicate ScreenCaptureKit microphone PCM.
            break
        @unknown default: break
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        queue.async { [weak self] in self?.fail(error) }
    }

    private func tick() {
        guard active, firstFailure == nil else { return }
        if screen == nil, let startClock,
           DispatchTime.now().uptimeNanoseconds - startClock.uptimeNanoseconds > 5_000_000_000 {
            fail(RecordingError.noFrames)
            return
        }
        let time = CMClockGetTime(CMClockGetHostTimeClock())
        render(at: time)
        appendMutedSilence(until: time)
    }

    private func render(at timestamp: CMTime, finalFrame: Bool = false) {
        guard let screen, firstFailure == nil || finalFrame, !finishing || finalFrame else { return }
        autoreleasepool {
            if !hasStarted {
                guard writer.startWriting() else { fail(writer.error ?? RecordingError.writerFailed); return }
                sessionStart = timestamp
                writer.startSession(atSourceTime: timestamp)
                hasStarted = true
            }
            guard writer.status == .writing else { fail(writer.error ?? RecordingError.writerFailed); return }
            guard videoInput.isReadyForMoreMediaData else { return }
            #if DEBUG
            let isReady = finalFrame ? (finalVideoReadinessForTesting?() ?? true)
                                     : (videoReadinessForTesting?() ?? true)
            guard isReady else { return }
            #endif
            if latestVideoTime.isValid, CMTimeCompare(timestamp, latestVideoTime) <= 0 { return }
            let cameraFrame = cameraIsEnabled()
                ? (finalFrame && !active ? stoppedCameraFrame : cameraFrameProvider()) : nil
            let hasOverlay = cameraFrame != nil && rect.width * bounds.width >= 2 && rect.height * bounds.height >= 2
            var effectFrame: CameraEffectFrame?
            if hasOverlay, shape == .circle, let cameraEffectState {
                let frame = voiceEnvelope.frame(at: timestamp.seconds,
                    microphoneEnabled: enabledGain(1, microphone: true) > 0)
                effectFrame = frame
                if active { cameraEffectState.publish(frame) }
            } else {
                voiceEnvelope.reset()
                cameraEffectState?.reset()
            }
            // Screen-only recordings need no GPU composition or extra full-size copy.
            if !hasOverlay,
               CVPixelBufferGetWidth(screen) == Int(bounds.width),
               CVPixelBufferGetHeight(screen) == Int(bounds.height),
               CVPixelBufferGetPixelFormatType(screen) == kCVPixelFormatType_32BGRA {
                appendVideo(screen, at: timestamp)
                return
            }
            guard let pool = adaptor.pixelBufferPool else { fail(RecordingError.writerSetup); return }
            var output: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &output) == kCVReturnSuccess,
                  let output else { fail(RecordingError.frameAllocation); return }

            var image = CIImage(cvPixelBuffer: screen)
            if image.extent.size != bounds.size {
                image = image.transformed(by: CGAffineTransform(scaleX: bounds.width / image.extent.width,
                                                                y: bounds.height / image.extent.height))
            }
            if hasOverlay, let cameraFrame {
                image = compositeCamera(cameraFrame, over: image)
                if let effectFrame {
                    let face = CGRect(x: rect.minX * bounds.width, y: rect.minY * bounds.height,
                                      width: rect.width * bounds.width, height: rect.height * bounds.height)
                    if let ring = ringRenderer.image(around: face, frame: effectFrame) {
                        image = ring.composited(over: image)
                    }
                }
            }
            context.render(image, to: output, bounds: bounds, colorSpace: colorSpace)
            appendVideo(output, at: timestamp)
        }
    }

    private func appendVideo(_ frame: CVPixelBuffer, at timestamp: CMTime) {
        guard adaptor.append(frame, withPresentationTime: timestamp) else {
            fail(writer.error ?? RecordingError.writerFailed)
            return
        }
        latestVideoTime = timestamp
        #if DEBUG
        encodedVideoFrameCount += 1
        #endif
    }

    /// Called only on the writer queue after live capture and timer work have stopped.
    private func drainFinalFrame(deadline: DispatchTime, completion: @escaping () -> Void) {
        guard writer.status == .writing, requestedStopTime.isNumeric,
              CMTimeCompare(requestedStopTime, latestVideoTime) > 0 else {
            completion()
            return
        }
        if videoInput.isReadyForMoreMediaData {
            render(at: requestedStopTime, finalFrame: true)
            if CMTimeCompare(latestVideoTime, requestedStopTime) >= 0 {
                completion()
                return
            }
        }
        if DispatchTime.now() < deadline {
            queue.asyncAfter(deadline: .now() + .milliseconds(5)) { [self] in
                drainFinalFrame(deadline: deadline, completion: completion)
            }
        } else {
            // Preserve a playable captured movie even if the encoder cannot drain.
            warningMessage = "The recording was saved, but its final video frame could not be extended."
            completion()
        }
    }

    private func compositeCamera(_ frame: CVPixelBuffer, over background: CIImage) -> CIImage {
        let target = CGRect(x: rect.minX * bounds.width, y: rect.minY * bounds.height,
                            width: rect.width * bounds.width, height: rect.height * bounds.height)
        guard target.width >= 2, target.height >= 2 else { return background }
        var image = CIImage(cvPixelBuffer: frame)
        // Mirror horizontally for the familiar webcam preview, then crop to fill the chosen shape.
        image = image.transformed(by: CGAffineTransform(translationX: image.extent.width, y: 0).scaledBy(x: -1, y: 1))
        let scale = max(target.width / image.extent.width, target.height / image.extent.height)
        image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        image = image.transformed(by: CGAffineTransform(translationX: target.midX - image.extent.midX,
                                                        y: target.midY - image.extent.midY)).cropped(to: target)
        let mask = cameraMask(target)
        return image.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: background,
            kCIInputMaskImageKey: mask
        ])
    }

    private func cameraMask(_ target: CGRect) -> CIImage {
        let key = CameraMaskKey(shape: shape, target: target)
        if maskKey == key, let maskImage { return maskImage }
        let width = max(1, Int(ceil(target.width)))
        let height = max(1, Int(ceil(target.height)))
        let bitmap = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                               bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
        bitmap.setFillColor(gray: 1, alpha: 1)
        let local = CGRect(x: 0, y: 0, width: width, height: height)
        if shape == .circle { bitmap.fillEllipse(in: local) }
        else {
            let radius = min(local.width, local.height) * 0.16
            bitmap.addPath(CGPath(roundedRect: local, cornerWidth: radius, cornerHeight: radius, transform: nil))
            bitmap.fillPath()
        }
        let mask = CIImage(cgImage: bitmap.makeImage()!)
            .transformed(by: CGAffineTransform(scaleX: target.width / CGFloat(width), y: target.height / CGFloat(height)))
            .transformed(by: CGAffineTransform(translationX: target.minX, y: target.minY))
        maskKey = key
        maskImage = mask
        return mask
    }

    private func appendAudio(_ buffer: CMSampleBuffer, to input: AVAssetWriterInput?, gain: Double,
                             microphone: Bool, lastTime: inout CMTime, endTime: inout CMTime,
                             format: inout CMAudioFormatDescription?) {
        guard active, hasStarted, let input, input.isReadyForMoreMediaData, firstFailure == nil else { return }
        let time = CMSampleBufferGetPresentationTimeStamp(buffer)
        guard time.isValid, CMTimeCompare(time, sessionStart) >= 0,
              !lastTime.isValid || CMTimeCompare(time, lastTime) > 0 else { return }
        do {
            guard let description = CMSampleBufferGetFormatDescription(buffer),
                  let stream = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee,
                  stream.mSampleRate.isFinite, stream.mSampleRate >= 1,
                  stream.mSampleRate <= Double(Int32.max) else { return }
            if let previous = format, !CMFormatDescriptionEqual(previous, otherFormatDescription: description) {
                throw RecordingError.audioFormatChanged
            }
            format = description
            // Audio encoders may concatenate PCM packets across timestamp gaps. Fill those gaps
            // explicitly so an off/on switch cannot move later audio earlier in the saved MP4.
            if endTime.isValid {
                guard CMTimeSubtract(time, endTime).seconds >= -0.5 / stream.mSampleRate else { return }
                guard try appendSilence(until: time, to: input, format: description, endTime: &endTime) else { return }
            }
            let adjusted = try AudioGain.applying(enabledGain(gain, microphone: microphone), to: buffer)
            guard input.append(adjusted) else { fail(writer.error ?? RecordingError.writerFailed); return }
            if microphone, cameraEffectState != nil {
                let rms = (try? PCMLevelMeter.measure(adjusted).rms) ?? 0
                voiceEnvelope.ingest(rms: rms, at: time.seconds)
            }
            endTime = CMTimeAdd(time, CMTime(value: Int64(CMSampleBufferGetNumSamples(buffer)),
                                            timescale: CMTimeScale(stream.mSampleRate.rounded())))
        } catch {
            fail(error)
            return
        }
        lastTime = time
    }

    private func appendMutedSilence(until time: CMTime) {
        guard hasStarted, writer.status == .writing, firstFailure == nil else { return }
        do {
            if enabledGain(1, microphone: true) == 0, let input = microphoneInput, let format = microphoneFormat {
                _ = try appendSilence(until: time, to: input, format: format, endTime: &latestMicrophoneEnd)
            }
            if enabledGain(1, microphone: false) == 0, let input = systemInput, let format = systemFormat {
                _ = try appendSilence(until: time, to: input, format: format, endTime: &latestSystemEnd)
            }
        } catch { fail(error) }
    }

    private func appendSilence(until target: CMTime, to input: AVAssetWriterInput,
                               format: CMAudioFormatDescription, endTime: inout CMTime) throws -> Bool {
        guard endTime.isValid,
              let rate = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee.mSampleRate,
              rate.isFinite, rate >= 1, rate <= Double(Int32.max) else { return true }
        let gap = CMTimeSubtract(target, endTime).seconds
        guard gap.isFinite, gap > 0 else { return true }
        let requestedFrames = (gap * rate).rounded(.down)
        guard requestedFrames.isFinite, requestedFrames >= 0,
              requestedFrames < Double(Int.max) else { throw RecordingError.audioFormatChanged }
        var remaining = Int(requestedFrames)
        let maximum = Int(rate) // Bound allocations when recovering from a long interruption.
        while remaining > 0 {
            guard input.isReadyForMoreMediaData else { return false }
            let frames = min(remaining, maximum)
            let silence = try AudioGain.silence(format: format, frameCount: frames, at: endTime)
            guard input.append(silence) else { throw writer.error ?? RecordingError.writerFailed }
            endTime = CMTimeAdd(endTime, CMTime(value: Int64(frames), timescale: CMTimeScale(rate.rounded())))
            remaining -= frames
        }
        return input.isReadyForMoreMediaData
    }

    private func fail(_ error: Error) {
        guard firstFailure == nil, !finishing else { return }
        firstFailure = error
        updateEffectVisibility(running: false)
        active = false
        timer?.cancel()
        timer = nil
        onFailure?(error)
    }

    private func exportMixedAudio() async throws {
        #if DEBUG
        if let audioExportFailureForTesting { throw audioExportFailureForTesting }
        #endif
        try await MixedAudioExporter.export(source: temporaryURL, to: finalURL)
        try FileManager.default.removeItem(at: temporaryURL)
    }

    private static func audioInput() -> AVAssetWriterInput {
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 192_000
        ])
        input.expectsMediaDataInRealTime = true
        return input
    }

    private func cleanupScratchFiles() {
        let folder = temporaryURL.deletingLastPathComponent()
        let prefix = temporaryURL.lastPathComponent + ".sb-"
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        for file in files where file.lastPathComponent.hasPrefix(prefix) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private static func clamped(_ rect: CGRect) -> CGRect {
        guard rect.origin.x.isFinite, rect.origin.y.isFinite, rect.width.isFinite, rect.height.isFinite else { return .zero }
        let width = min(1, max(0, rect.width))
        let height = min(1, max(0, rect.height))
        return CGRect(x: min(1 - width, max(0, rect.minX)), y: min(1 - height, max(0, rect.minY)),
                      width: width, height: height)
    }
}

private enum RecordingError: LocalizedError {
    case alreadyRecording, screenPermission, microphonePermission, displayUnavailable
    case writerSetup, writerFailed, noFrames, frameAllocation
    case captureFailed(String)
    case audioUpdateBusy, audioTransition
    case audioFormatChanged

    var errorDescription: String? {
        switch self {
        case .alreadyRecording: return "A recording is already in progress."
        case .screenPermission: return "Allow Horus in System Settings → Privacy & Security → Screen & System Audio Recording, then reopen the app."
        case .microphonePermission: return "Allow Horus in System Settings → Privacy & Security → Microphone, or leave Microphone off."
        case .displayUnavailable: return "The selected display is no longer connected. Reconnect it and try again."
        case .writerSetup: return "The MP4 encoder could not be configured. Try recording again."
        case .writerFailed: return "The video could not be saved. Check available disk space and access to Downloads."
        case .noFrames: return "No screen frames were received. Check screen recording permission and try again."
        case .frameAllocation: return "There is not enough memory to record the video. Close other apps and try again."
        case .captureFailed(let message): return "Recording could not start: \(message)"
        case .audioUpdateBusy: return "An audio change is already in progress. Try again in a moment."
        case .audioTransition: return "Wait for the recording to start or finish before changing audio."
        case .audioFormatChanged: return "An audio device changed format during recording. The captured video was preserved. Start a new recording to use the new device."
        }
    }
}
