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
    @Published var errorMessage: String?
    var onFinished: ((URL) -> Void)?

    private var stream: SCStream?
    private var recorder: MovieRecorder?
    private var clock: Timer?
    private var startedAt: Date?
    private var runID: UUID?
    private var failureMessage: String?
    private var microphoneGain: Double = 1
    private var systemGain: Double = 1

    func start(displayID: CGDirectDisplayID, camera: CameraService, overlayRect: CGRect,
               shape: CameraShape, microphone: Bool, systemAudio: Bool,
               microphoneGain: Double = 1, systemGain: Double = 1) async throws {
        guard state == .idle else { throw RecordingError.alreadyRecording }
        let id = UUID()
        runID = id
        state = .starting
        errorMessage = nil
        failureMessage = nil
        elapsed = 0
        self.microphoneGain = AudioGain.clamped(microphoneGain)
        self.systemGain = AudioGain.clamped(systemGain)

        do {
            try checkStart(id)
            guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
                throw RecordingError.screenPermission
            }
            if microphone {
                let authorized: Bool
                switch AVCaptureDevice.authorizationStatus(for: .audio) {
                case .authorized: authorized = true
                case .notDetermined: authorized = await AVCaptureDevice.requestAccess(for: .audio)
                default: authorized = false
                }
                guard authorized else { throw RecordingError.microphonePermission }
            }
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
            // Match the studio's resolution estimate and use even H.264 dimensions.
            let nativeWidth = CGDisplayPixelsWide(displayID)
            let nativeHeight = CGDisplayPixelsHigh(displayID)
            let outputSize = OverlayGeometry.outputSize(displaySize: CGSize(width: nativeWidth, height: nativeHeight))
            config.width = Int(outputSize.width)
            config.height = Int(outputSize.height)
            config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
            config.queueDepth = 5
            config.pixelFormat = kCVPixelFormatType_32BGRA
            config.colorSpaceName = CGColorSpace.sRGB
            config.showsCursor = true
            config.capturesAudio = systemAudio
            config.excludesCurrentProcessAudio = true
            config.sampleRate = 48_000
            config.channelCount = 2
            config.captureMicrophone = microphone

            let movie = try MovieRecorder(width: config.width, height: config.height, camera: camera,
                                          rect: overlayRect, shape: shape,
                                          microphone: microphone, systemAudio: systemAudio,
                                          microphoneGain: self.microphoneGain, systemGain: self.systemGain)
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
            if systemAudio { try capture.addStreamOutput(movie, type: .audio, sampleHandlerQueue: movie.queue) }
            if microphone { try capture.addStreamOutput(movie, type: .microphone, sampleHandlerQueue: movie.queue) }
            recorder = movie
            stream = capture
            try await capture.startCapture()
            try checkStart(id)
            movie.begin()
            startedAt = Date()
            state = .recording
            clock = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, let startedAt = self.startedAt, self.state == .recording else { return }
                    self.elapsed = Date().timeIntervalSince(startedAt)
                }
            }
        } catch {
            if runID == id {
                clock?.invalidate()
                clock = nil
                if let stream { try? await stream.stopCapture() }
                await recorder?.cancel()
                stream = nil
                recorder = nil
                state = .idle
                runID = nil
                if !(error is CancellationError) { errorMessage = error.localizedDescription }
            }
            throw error
        }
    }

    /// Rectangle uses normalized bottom-left display coordinates.
    func updateOverlay(rect: CGRect, shape: CameraShape) {
        recorder?.updateOverlay(rect: rect, shape: shape)
    }

    func updateAudioGains(microphone: Double, system: Double) {
        microphoneGain = AudioGain.clamped(microphone)
        systemGain = AudioGain.clamped(system)
        recorder?.updateAudioGains(microphone: microphoneGain, system: systemGain)
    }

    func stop() async {
        guard state != .idle, state != .stopping else { return }
        let id = runID
        state = .stopping
        clock?.invalidate()
        clock = nil
        if let startedAt { elapsed = Date().timeIntervalSince(startedAt) }
        // Stop the compositor immediately, then drain ScreenCaptureKit and finish the writer.
        recorder?.pause()
        if let stream {
            do { try await stream.stopCapture() }
            catch { if failureMessage == nil { failureMessage = error.localizedDescription } }
        }
        let result = await recorder?.finish()
        let savingWarning = recorder?.warningMessage
        guard runID == id else { return }
        stream = nil
        recorder = nil
        startedAt = nil
        runID = nil
        state = .idle

        switch result {
        case .success(let url):
            errorMessage = savingWarning
            if let failureMessage {
                errorMessage = "La registrazione si è interrotta: \(failureMessage) Il video acquisito è stato salvato."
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
}

/// All stream and writer work runs on one queue; no writer or camera work blocks the UI.
final class MovieRecorder: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "app.webcam.movie", qos: .userInitiated)
    var onFailure: ((Error) -> Void)?
    private(set) var warningMessage: String?
    #if DEBUG
    var audioExportFailureForTesting: Error?
    #endif

    private let writer: AVAssetWriter
    private let videoInput: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let systemInput: AVAssetWriterInput?
    private let microphoneInput: AVAssetWriterInput?
    private let cameraFrameProvider: () -> CVPixelBuffer?
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private let bounds: CGRect
    private let temporaryURL: URL
    private let finalURL: URL
    private let mixAudio: Bool
    private var rect: CGRect
    private var shape: CameraShape
    private var screen: CVPixelBuffer?
    private var timer: DispatchSourceTimer?
    private var hasStarted = false
    private var active = false
    private var finishing = false
    private var sessionStart = CMTime.invalid
    private var latestVideoTime = CMTime.invalid
    private var latestSystemTime = CMTime.invalid
    private var latestMicrophoneTime = CMTime.invalid
    private var microphoneGain: Double
    private var systemGain: Double
    private var startClock: DispatchTime?
    private var firstFailure: Error?
    private var maskKey: String?
    private var maskImage: CIImage?
    private static let frameDuration = CMTime(value: 1, timescale: 30)

    init(width: Int, height: Int, camera: CameraService, rect: CGRect, shape: CameraShape,
         microphone: Bool, systemAudio: Bool, microphoneGain: Double = 1, systemGain: Double = 1,
         outputDirectory: URL? = nil,
         cameraFrameProvider: (() -> CVPixelBuffer?)? = nil) throws {
        self.cameraFrameProvider = cameraFrameProvider ?? { camera.latestPixelBuffer() }
        self.rect = Self.clamped(rect)
        self.shape = shape
        self.microphoneGain = AudioGain.clamped(microphoneGain)
        self.systemGain = AudioGain.clamped(systemGain)
        bounds = CGRect(x: 0, y: 0, width: width, height: height)
        mixAudio = microphone && systemAudio
        let downloads = try outputDirectory ?? FileManager.default.url(for: .downloadsDirectory, in: .userDomainMask,
                                                                        appropriateFor: nil, create: true)
        let date = DateFormatter()
        date.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let basename = "Webcam \(date.string(from: Date())) \(UUID().uuidString.prefix(4))"
        finalURL = downloads.appendingPathComponent(basename).appendingPathExtension("mp4")
        temporaryURL = downloads.appendingPathComponent(".\(basename)-recording").appendingPathExtension("mp4")
        writer = try AVAssetWriter(outputURL: temporaryURL, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: min(36_000_000, max(6_000_000, width * height * 5)),
                AVVideoExpectedSourceFrameRateKey: 30,
                AVVideoMaxKeyFrameIntervalKey: 60,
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
            startClock = .now()
            let clock = DispatchSource.makeTimerSource(queue: queue)
            clock.schedule(deadline: .now(), repeating: 1.0 / 30.0, leeway: .milliseconds(2))
            clock.setEventHandler { [weak self] in self?.tick() }
            timer = clock
            clock.resume()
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
    func acceptAudioFrameForTesting(_ buffer: CMSampleBuffer, microphone: Bool) {
        queue.async { [self] in
            if microphone { appendAudio(buffer, to: microphoneInput, gain: microphoneGain, lastTime: &latestMicrophoneTime) }
            else { appendAudio(buffer, to: systemInput, gain: systemGain, lastTime: &latestSystemTime) }
        }
    }
    #endif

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
        }
    }

    func pause() {
        queue.async { [self] in
            // One last image extends the video to the actual stop time, including a static screen.
            if active { render(at: CMClockGetTime(CMClockGetHostTimeClock())) }
            active = false
            timer?.cancel()
            timer = nil
        }
    }

    func cancel() async {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                active = false
                finishing = true
                timer?.cancel()
                timer = nil
                writer.cancelWriting()
                try? FileManager.default.removeItem(at: temporaryURL)
                cleanupScratchFiles()
                continuation.resume()
            }
        }
    }

    func finish() async -> Result<URL, Error> {
        defer { cleanupScratchFiles() }
        let writing: Result<Void, Error> = await withCheckedContinuation { continuation in
            queue.async { [self] in
                active = false
                finishing = true
                timer?.cancel()
                timer = nil
                screen = nil
                guard hasStarted, latestVideoTime.isNumeric else {
                    writer.cancelWriting()
                    continuation.resume(returning: .failure(firstFailure ?? RecordingError.noFrames))
                    return
                }
                guard writer.status == .writing else {
                    continuation.resume(returning: .failure(writer.error ?? firstFailure ?? RecordingError.writerFailed))
                    return
                }
                writer.endSession(atSourceTime: CMTimeAdd(latestVideoTime, Self.frameDuration))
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
                ? "Il video è stato salvato, ma non è stato possibile unire microfono e audio di sistema. Le due tracce audio restano separate."
                : "Il video è stato salvato con un nome temporaneo."
            do {
                if FileManager.default.fileExists(atPath: finalURL.path) {
                    try FileManager.default.removeItem(at: finalURL)
                }
                try FileManager.default.moveItem(at: temporaryURL, to: finalURL)
                return .success(finalURL)
            } catch {
                // Keep the recoverable original even if Downloads cannot accept a rename.
                if FileManager.default.fileExists(atPath: temporaryURL.path) {
                    warningMessage = "Il video è stato conservato nel file \(temporaryURL.lastPathComponent). Impossibile completare il salvataggio: \(error.localizedDescription)"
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
            appendAudio(sampleBuffer, to: systemInput, gain: systemGain, lastTime: &latestSystemTime)
        case .microphone:
            appendAudio(sampleBuffer, to: microphoneInput, gain: microphoneGain, lastTime: &latestMicrophoneTime)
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
        render(at: CMClockGetTime(CMClockGetHostTimeClock()))
    }

    private func render(at timestamp: CMTime) {
        guard let screen, firstFailure == nil, !finishing else { return }
        autoreleasepool {
            if !hasStarted {
                guard writer.startWriting() else { fail(writer.error ?? RecordingError.writerFailed); return }
                sessionStart = timestamp
                writer.startSession(atSourceTime: timestamp)
                hasStarted = true
            }
            guard writer.status == .writing else { fail(writer.error ?? RecordingError.writerFailed); return }
            guard videoInput.isReadyForMoreMediaData else { return }
            if latestVideoTime.isValid, CMTimeCompare(timestamp, latestVideoTime) <= 0 { return }
            guard let pool = adaptor.pixelBufferPool else { fail(RecordingError.writerSetup); return }
            var output: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &output) == kCVReturnSuccess,
                  let output else { fail(RecordingError.frameAllocation); return }

            var image = CIImage(cvPixelBuffer: screen)
            if image.extent.size != bounds.size {
                image = image.transformed(by: CGAffineTransform(scaleX: bounds.width / image.extent.width,
                                                                y: bounds.height / image.extent.height))
            }
            if let cameraFrame = cameraFrameProvider() {
                image = compositeCamera(cameraFrame, over: image)
            }
            context.render(image, to: output, bounds: bounds, colorSpace: colorSpace)
            guard adaptor.append(output, withPresentationTime: timestamp) else {
                fail(writer.error ?? RecordingError.writerFailed)
                return
            }
            latestVideoTime = timestamp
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
        let key = "\(shape.rawValue)-\(target)"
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

    private func appendAudio(_ buffer: CMSampleBuffer, to input: AVAssetWriterInput?, gain: Double, lastTime: inout CMTime) {
        guard active, hasStarted, let input, input.isReadyForMoreMediaData, firstFailure == nil else { return }
        let time = CMSampleBufferGetPresentationTimeStamp(buffer)
        guard time.isValid, CMTimeCompare(time, sessionStart) >= 0,
              !lastTime.isValid || CMTimeCompare(time, lastTime) > 0 else { return }
        do {
            let adjusted = try AudioGain.applying(gain, to: buffer)
            guard input.append(adjusted) else { fail(writer.error ?? RecordingError.writerFailed); return }
        } catch {
            fail(error)
            return
        }
        lastTime = time
    }

    private func fail(_ error: Error) {
        guard firstFailure == nil, !finishing else { return }
        firstFailure = error
        active = false
        timer?.cancel()
        timer = nil
        onFailure?(error)
    }

    private func exportMixedAudio() async throws {
        #if DEBUG
        if let audioExportFailureForTesting { throw audioExportFailureForTesting }
        #endif
        let asset = AVURLAsset(url: temporaryURL)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        // If a device produced no audio samples, preserve the track that did arrive.
        guard audioTracks.count > 1 else {
            try FileManager.default.moveItem(at: temporaryURL, to: finalURL)
            return
        }
        let audioMix = AVMutableAudioMix()
        audioMix.inputParameters = audioTracks.map { track in
            let parameters = AVMutableAudioMixInputParameters(track: track)
            parameters.setVolume(1, at: .zero)
            return parameters
        }
        guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            throw RecordingError.writerSetup
        }
        exporter.audioMix = audioMix
        exporter.shouldOptimizeForNetworkUse = true
        try await exporter.export(to: finalURL, as: .mp4)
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

    var errorDescription: String? {
        switch self {
        case .alreadyRecording: return "Una registrazione è già in corso."
        case .screenPermission: return "Autorizza Webcam in Impostazioni di Sistema → Privacy e sicurezza → Registrazione schermo e audio di sistema, poi riapri l’app."
        case .microphonePermission: return "Autorizza Webcam in Impostazioni di Sistema → Privacy e sicurezza → Microfono, oppure disattiva la registrazione del microfono."
        case .displayUnavailable: return "Lo schermo selezionato non è più collegato. Scegli un altro schermo."
        case .writerSetup: return "Impossibile configurare la codifica MP4. Prova con un altro schermo."
        case .writerFailed: return "Impossibile salvare il video. Controlla lo spazio disponibile e l’accesso alla cartella Download."
        case .noFrames: return "Nessuna immagine ricevuta dallo schermo. Controlla il permesso di registrazione dello schermo e riprova."
        case .frameAllocation: return "Memoria insufficiente per registrare il video. Chiudi altre app e riprova."
        case .captureFailed(let message): return "Impossibile avviare la registrazione: \(message)"
        }
    }
}
