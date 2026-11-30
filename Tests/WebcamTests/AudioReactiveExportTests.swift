import AVFoundation
import CoreVideo
import XCTest
@testable import Horus

/// Exercises saved H.264 pixels using synthetic PCM, without capturing or playing any audio.
@MainActor
final class AudioReactiveExportTests: XCTestCase {
    private let cameraRect = CGRect(x: 0.35, y: 0.2, width: 0.3, height: 0.4)
    // Strong contrast keeps subpixel quiet tips measurable after H.264 inter-frame encoding.
    private let background: [UInt8] = [55, 55, 55, 255]
    private let cameraColor: [UInt8] = [45, 65, 95, 255]
    private let quietMarker: [UInt8] = [30, 30, 230, 255]
    private let voiceMarker: [UInt8] = [30, 230, 30, 255]
    private let offMarker: [UInt8] = [230, 30, 30, 255]
    private let reenabledMarker: [UInt8] = [190, 30, 190, 255]

    func testSavedWhiteRingShowsQuietTipsReactsToVoiceDisappearsWhenMutedAndReturnsOnReenable() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let camera = CameraService()
        camera.installFrameForTesting(try solidFrame(width: 192, height: 192, color: cameraColor))
        let state = CameraEffectState()
        let recorder = try makeRecorder(camera: camera, state: state, in: directory,
                                        microphone: true, systemAudio: false)
        // Prepare every screen before the real-time clock starts. Changing a gate must not
        // leave its old phase marker visible while a new synthetic image is being allocated.
        let quietScreen = try screenFrame(marker: quietMarker)
        let voiceScreen = try screenFrame(marker: voiceMarker)
        let offScreen = try screenFrame(marker: offMarker)
        let reenabledScreen = try screenFrame(marker: reenabledMarker)
        recorder.acceptScreenFrame(quietScreen)
        recorder.begin()
        do {
            try await waitForVideoFrames(8, from: recorder)
            recorder.acceptScreenFrame(voiceScreen)
            let speakingLevel = try await feedTone(to: recorder, state: state, microphone: true, packets: 24)
            XCTAssertGreaterThan(speakingLevel, 0.6, "The captured microphone must drive the shared effect frame")

            recorder.setAudioEnabled(microphone: false, systemAudio: false)
            XCTAssertEqual(state.snapshot(), .hidden, "Mute must hide the desktop ring immediately")
            recorder.acceptScreenFrame(offScreen)
            // Queued or newly supplied microphone buffers must stay neutral while the gate is Off.
            let mutedLevel = try await feedTone(to: recorder, state: state, microphone: true, packets: 14)
            XCTAssertEqual(mutedLevel, 0)
            XCTAssertFalse(state.snapshot().isVisible)
            recorder.setAudioEnabled(microphone: true, systemAudio: false)
            XCTAssertEqual(state.snapshot(), .quiet, "Microphone On must immediately restore quiet tips")
            recorder.acceptScreenFrame(reenabledScreen)
            let reenabledLevel = try await feedTone(to: recorder, state: state, microphone: true,
                                                    packets: 14, amplitude: 0)
            XCTAssertEqual(reenabledLevel, 0, "Reenabling must not revive pre-mute speech")
            XCTAssertTrue(state.snapshot().isVisible)
            recorder.pause()
            let frames = try await decodedFrames(recorder.finish().get())
            let quiet = frames.filter { hasMarker($0, quietMarker) }
            let voice = frames.filter { hasMarker($0, voiceMarker) }
            let muted = frames.filter { hasMarker($0, offMarker) }
            let reenabled = frames.filter { hasMarker($0, reenabledMarker) }
            XCTAssertGreaterThanOrEqual(quiet.count, 3)
            XCTAssertGreaterThanOrEqual(voice.count, 7)
            XCTAssertGreaterThanOrEqual(muted.count, 7)
            XCTAssertGreaterThanOrEqual(reenabled.count, 5)
            let quietDensity = try meanWhiteInkDensity(Array(quiet.suffix(3)))
            for frame in quiet.suffix(3) {
                XCTAssertGreaterThan(try whiteTipDensity(frame), 0.002,
                                     "Microphone On with silence must retain visible white tips")
            }
            // A synchronous mute can precede the queued phase marker by one video tick.
            let voiceDensities = try voice.dropLast(2).suffix(5).map(annulusWhiteInkDensity)
            XCTAssertGreaterThan(try XCTUnwrap(voiceDensities.min()), quietDensity + 0.015,
                                 "Every settled voice frame must extend white strokes beyond their quiet tips")
            // On can precede the queued next marker by a video tick, just as Off can.
            for frame in muted.dropLast(2).suffix(5) {
                XCTAssertLessThanOrEqual(try allRingWhiteDensity(frame), 0.0005,
                                         "Microphone Off must remove all saved ticks, including quiet tips")
                try assertCameraCenter(frame)
            }
            for frame in reenabled.suffix(5) {
                XCTAssertGreaterThan(try whiteTipDensity(frame), 0.002,
                                     "Microphone On must restore the saved white tips without new speech")
                XCTAssertLessThanOrEqual(try annulusWhiteInkDensity(frame), quietDensity + 0.004)
            }
            XCTAssertFalse(camera.isRunning)
            XCTAssertNotNil(camera.latestPixelBuffer())
        } catch {
            await recorder.cancel()
            throw error
        }
    }

    func testQueuedPreMuteMicrophoneCannotWriteOldVoiceAfterOffOn() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let camera = CameraService()
        camera.installFrameForTesting(try solidFrame(width: 192, height: 192, color: cameraColor))
        let state = CameraEffectState()
        let recorder = try makeRecorder(camera: camera, state: state, in: directory,
                                        microphone: true, systemAudio: false)
        let quietScreen = try screenFrame(marker: quietMarker)
        let reenabledScreen = try screenFrame(marker: reenabledMarker)
        recorder.acceptScreenFrame(quietScreen)
        recorder.begin()
        do {
            try await waitForVideoFrames(8, from: recorder)
            _ = try await feedTone(to: recorder, state: state, microphone: true, packets: 8, amplitude: 0)
            let oldVoice = try audioFrame(at: CMClockGetTime(CMClockGetHostTimeClock()),
                                         channels: 1, amplitude: 0.7)
            let release = DispatchSemaphore(value: 0)
            await withCheckedContinuation { continuation in
                recorder.queue.async {
                    continuation.resume()
                    release.wait()
                }
            }
            // This callback belongs to the old enabled generation, even though the writer
            // cannot process it until both synchronous switch changes have completed.
            recorder.acceptAudioFrameForTesting(oldVoice, microphone: true)
            recorder.setAudioEnabled(microphone: false, systemAudio: false)
            XCTAssertEqual(state.snapshot(), .hidden)
            recorder.setAudioEnabled(microphone: true, systemAudio: false)
            XCTAssertEqual(state.snapshot(), .quiet)
            recorder.acceptScreenFrame(reenabledScreen)
            release.signal()

            let level = try await feedTone(to: recorder, state: state, microphone: true,
                                           packets: 16, amplitude: 0)
            XCTAssertEqual(level, 0, "A newly enabled microphone must not revive queued old speech")
            recorder.pause()
            let url = try await recorder.finish().get()
            let frames = try await decodedFrames(url)
            let quiet = frames.filter { hasMarker($0, quietMarker) }
            let reenabled = frames.filter { hasMarker($0, reenabledMarker) }
            XCTAssertGreaterThanOrEqual(quiet.count, 3)
            XCTAssertGreaterThanOrEqual(reenabled.count, 5)
            let quietDensity = try meanWhiteInkDensity(Array(quiet.suffix(3)))
            for frame in reenabled {
                XCTAssertGreaterThan(try whiteTipDensity(frame), 0.002)
                XCTAssertLessThanOrEqual(try annulusWhiteInkDensity(frame), quietDensity + 0.004,
                                         "The saved ring must stay quiet after Off then On")
            }
            // The queued envelope reset can hide a leaked packet visually. Decode AAC too,
            // so a callback written under the reopened gate cannot pass unnoticed.
            try await assertSavedAudioIsSilent(url)
            XCTAssertNil(recorder.warningMessage)
            XCTAssertFalse(camera.isRunning)
        } catch {
            await recorder.cancel()
            throw error
        }
    }

    func testSystemAudioToneDoesNotAnimateTheSavedVoiceRing() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let camera = CameraService()
        camera.installFrameForTesting(try solidFrame(width: 192, height: 192, color: cameraColor))
        let state = CameraEffectState()
        let recorder = try makeRecorder(camera: camera, state: state, in: directory,
                                        microphone: true, systemAudio: true)
        let quietScreen = try screenFrame(marker: quietMarker)
        let systemScreen = try screenFrame(marker: voiceMarker)
        recorder.acceptScreenFrame(quietScreen)
        recorder.begin()
        do {
            try await waitForVideoFrames(8, from: recorder)
            recorder.acceptScreenFrame(systemScreen)
            // Keep Microphone enabled and supply silence, so its gate cannot hide an accidental
            // attempt to meter the system route. The only audible PCM here is the system tone.
            let systemLevel = try await feedTone(to: recorder, state: state, microphone: false,
                                                 packets: 20, supplySilentMicrophone: true)
            XCTAssertEqual(systemLevel, 0, "Mac Audio must never drive the voice-only effect")
            recorder.pause()
            let frames = try await decodedFrames(recorder.finish().get())
            let quiet = frames.filter { hasMarker($0, quietMarker) }
            let system = frames.filter { hasMarker($0, voiceMarker) }
            XCTAssertGreaterThanOrEqual(quiet.count, 3)
            XCTAssertGreaterThanOrEqual(system.count, 5)
            let quietDensity = try meanWhiteInkDensity(Array(quiet.suffix(3)))
            for frame in system.suffix(5) {
                XCTAssertGreaterThan(try whiteTipDensity(frame), 0.002)
                XCTAssertLessThanOrEqual(try annulusWhiteInkDensity(frame), quietDensity + 0.004,
                                         "A loud system-only tone must leave the saved camera ring neutral")
            }
            XCTAssertFalse(camera.isRunning)
        } catch {
            await recorder.cancel()
            throw error
        }
    }

    func testCameraOffRemovesCameraAndRingFromSavedFramesEvenWithRetainedFrameAndLoudMicrophone() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let camera = CameraService()
        camera.installFrameForTesting(try solidFrame(width: 192, height: 192, color: cameraColor))
        let state = CameraEffectState()
        let recorder = try makeRecorder(camera: camera, state: state, in: directory,
                                        microphone: true, systemAudio: false)
        let voiceScreen = try screenFrame(marker: voiceMarker)
        let offScreen = try screenFrame(marker: offMarker)
        recorder.acceptScreenFrame(voiceScreen)
        recorder.begin()
        do {
            try await waitForVideoFrames(3, from: recorder)
            let speakingLevel = try await feedTone(to: recorder, state: state, microphone: true, packets: 20)
            XCTAssertGreaterThan(speakingLevel, 0.6)
            recorder.setCameraEnabled(false)
            XCTAssertEqual(state.snapshot(), .hidden)
            recorder.acceptScreenFrame(offScreen)
            let hiddenLevel = try await feedTone(to: recorder, state: state, microphone: true, packets: 14)
            XCTAssertEqual(hiddenLevel, 0)
            recorder.pause()
            let frames = try await decodedFrames(recorder.finish().get())
            let visible = frames.filter { hasMarker($0, voiceMarker) }
            let hidden = frames.filter { hasMarker($0, offMarker) }
            XCTAssertGreaterThanOrEqual(visible.count, 3)
            XCTAssertGreaterThanOrEqual(hidden.count, 5)
            XCTAssertGreaterThan(try meanWhiteInkDensity(Array(visible.dropLast(2).suffix(3))), 0.015)
            for frame in hidden { try assertScreenOnly(frame) }
            XCTAssertNotNil(camera.latestPixelBuffer(), "Camera Off must gate a still-available camera frame")
            XCTAssertFalse(camera.isRunning)
        } catch {
            await recorder.cancel()
            throw error
        }
    }

    func testCameraServiceCanStopBeforeBackpressuredFinalFrameWithoutLosingSavedCameraAndVoiceRing() async throws {
        try await verifyStoppedCameraTail(cameraOff: false)
    }

    func testCameraOffAfterPreservingPauseRemovesRetainedCameraAndRingFromFinalFrame() async throws {
        try await verifyStoppedCameraTail(cameraOff: true)
    }

    func testFinishingWithoutAnExplicitPauseKeepsSavedCamera() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let camera = CameraService()
        camera.installFrameForTesting(try solidFrame(width: 192, height: 192, color: cameraColor))
        let recorder = try makeRecorder(camera: camera, state: CameraEffectState(), in: directory,
                                        microphone: false, systemAudio: false)
        recorder.acceptScreenFrame(try screenFrame(marker: voiceMarker))
        recorder.begin()
        do {
            try await waitForVideoFrames(5, from: recorder)
            let frames = try await decodedFrames(recorder.finish().get())
            let finalFrame = try XCTUnwrap(frames.last)
            try assertCameraCenter(finalFrame)
            XCTAssertLessThanOrEqual(try allRingWhiteDensity(finalFrame), 0.0005,
                                     "Starting with Microphone Off must omit every saved ring tick")
            XCTAssertNil(recorder.warningMessage)
        } catch {
            await recorder.cancel()
            throw error
        }
    }

    private func verifyStoppedCameraTail(cameraOff: Bool) async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let camera = CameraService()
        camera.installFrameForTesting(try solidFrame(width: 192, height: 192, color: cameraColor))
        let state = CameraEffectState()
        let recorder = try makeRecorder(camera: camera, state: state, in: directory,
                                        microphone: true, systemAudio: false)
        let videoGate = StopTailReadinessGate()
        let finalGate = StopTailReadinessGate(declinedAttempts: 3)
        recorder.videoReadinessForTesting = { videoGate.isReady() }
        recorder.finalVideoReadinessForTesting = { finalGate.isReady() }
        let voiceScreen = try screenFrame(marker: voiceMarker)
        let tailScreen = try screenFrame(marker: offMarker)
        recorder.acceptScreenFrame(voiceScreen)
        recorder.begin()
        do {
            try await waitForVideoFrames(5, from: recorder)
            let speakingLevel = try await feedTone(to: recorder, state: state, microphone: true, packets: 16)
            XCTAssertGreaterThan(speakingLevel, 0.6)
            videoGate.setReady(false)
            await withCheckedContinuation { continuation in
                recorder.queue.async { continuation.resume() }
            }
            let blockedCount = await recorder.videoFrameCountForTesting()
            recorder.acceptScreenFrame(tailScreen)
            _ = try await feedTone(to: recorder, state: state, microphone: true, packets: 10)

            await recorder.pausePreservingCamera()
            XCTAssertEqual(state.snapshot(), .hidden, "Pausing must hide the desktop voice effect before hardware release")
            recorder.setAudioEnabled(microphone: true, systemAudio: false)
            XCTAssertEqual(state.snapshot(), .hidden, "An audio update must not reopen the stopped desktop effect")
            camera.stop()
            XCTAssertNil(camera.latestPixelBuffer(), "The final render must survive the service clearing its live image")
            if cameraOff { recorder.setCameraEnabled(false) }
            let pausedCount = await recorder.videoFrameCountForTesting()
            XCTAssertEqual(pausedCount, blockedCount, "The stop-time image must still be blocked before final drain")

            let frames = try await decodedFrames(recorder.finish().get())
            let finalCount = await recorder.videoFrameCountForTesting()
            XCTAssertEqual(finalCount, blockedCount + 1, "Final drain must append exactly one stop-time image")
            XCTAssertGreaterThanOrEqual(finalGate.attemptCount, 4, "Final drain must survive repeated encoder backpressure")
            let finalFrame = try XCTUnwrap(frames.last)
            XCTAssertTrue(hasMarker(finalFrame, offMarker), "The final decoded frame must contain the paused screen image")
            if cameraOff {
                try assertScreenOnly(finalFrame)
            } else {
                try assertCameraCenter(finalFrame)
                XCTAssertGreaterThan(try annulusWhiteInkDensity(finalFrame), 0.015,
                    "The saved stop-time image must retain the microphone-driven ring as well as the camera")
            }
            XCTAssertEqual(state.snapshot(), .hidden, "Inactive final draining must not leave a frozen live voice effect")
            XCTAssertNil(recorder.warningMessage)
            XCTAssertFalse(camera.isRunning)
        } catch {
            await recorder.cancel()
            throw error
        }
    }

    private func makeRecorder(camera: CameraService, state: CameraEffectState, in directory: URL,
                              microphone: Bool, systemAudio: Bool) throws -> MovieRecorder {
        try MovieRecorder(width: 640, height: 480, camera: camera, rect: cameraRect,
            shape: .circle, microphone: microphone, systemAudio: systemAudio,
            outputDirectory: directory, cameraEnabled: true, cameraEffectState: state)
    }

    private func feedTone(to recorder: MovieRecorder, state: CameraEffectState,
                          microphone: Bool, packets: Int,
                          supplySilentMicrophone: Bool = false, amplitude: Float = 0.7) async throws -> Double {
        var largestLevel: Double = 0
        for _ in 0..<packets {
            let timestamp = CMClockGetTime(CMClockGetHostTimeClock())
            if supplySilentMicrophone {
                recorder.acceptAudioFrameForTesting(try audioFrame(at: timestamp, channels: 1, amplitude: 0),
                                                     microphone: true)
            }
            recorder.acceptAudioFrameForTesting(try audioFrame(at: timestamp,
                channels: microphone ? 1 : 2, amplitude: amplitude), microphone: microphone)
            try await Task.sleep(for: .milliseconds(20))
            largestLevel = max(largestLevel, state.snapshot().level)
        }
        await withCheckedContinuation { continuation in
            recorder.queue.async { continuation.resume() }
        }
        return max(largestLevel, state.snapshot().level)
    }

    private func waitForVideoFrames(_ minimum: Int, from recorder: MovieRecorder) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(30))
        while await recorder.videoFrameCountForTesting() < minimum {
            guard ContinuousClock.now < deadline else {
                throw NSError(domain: "AudioReactiveExportTests.frameTimeout", code: 1)
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func decodedFrames(_ url: URL) async throws -> [CVPixelBuffer] {
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let descriptions = try await track.load(.formatDescriptions)
        XCTAssertEqual(CMFormatDescriptionGetMediaSubType(try XCTUnwrap(descriptions.first)), kCMVideoCodecType_H264)
        let reader = try AVAssetReader(asset: asset)
        defer { reader.cancelReading() }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        XCTAssertTrue(reader.canAdd(output))
        reader.add(output)
        XCTAssertTrue(reader.startReading(), reader.error?.localizedDescription ?? "Reader failed")
        var frames: [CVPixelBuffer] = []
        while let sample = output.copyNextSampleBuffer() {
            frames.append(try XCTUnwrap(CMSampleBufferGetImageBuffer(sample)))
        }
        XCTAssertEqual(reader.status, .completed, reader.error?.localizedDescription ?? "Decode incomplete")
        return frames
    }

    private func assertSavedAudioIsSilent(_ url: URL) async throws {
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(tracks.count, 1)
        let track = try XCTUnwrap(tracks.first, "Fresh silent microphone packets must still produce an audio track")
        let reader = try AVAssetReader(asset: asset)
        defer { reader.cancelReading() }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMIsFloatKey: true,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsNonInterleaved: false
        ])
        XCTAssertTrue(reader.canAdd(output))
        reader.add(output)
        XCTAssertTrue(reader.startReading(), reader.error?.localizedDescription ?? "AAC reader failed")
        var peak: Float = 0
        var sampleCount = 0
        while let sample = output.copyNextSampleBuffer() {
            let block = try XCTUnwrap(CMSampleBufferGetDataBuffer(sample))
            let length = CMBlockBufferGetDataLength(block)
            var values = [Float](repeating: 0, count: length / MemoryLayout<Float>.size)
            let status = values.withUnsafeMutableBytes {
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: $0.baseAddress!)
            }
            XCTAssertEqual(status, noErr)
            for value in values { peak = max(peak, abs(value)) }
            sampleCount += values.count
        }
        XCTAssertEqual(reader.status, .completed, reader.error?.localizedDescription ?? "AAC decode failed")
        XCTAssertGreaterThan(sampleCount, 0)
        XCTAssertLessThan(peak, 0.0005, "Pre-mute speech must not leak into saved audio after Microphone On")
    }

    private func hasMarker(_ frame: CVPixelBuffer, _ color: [UInt8]) -> Bool {
        guard CVPixelBufferLockBaseAddress(frame, .readOnly) == kCVReturnSuccess else { return false }
        defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(frame) else { return false }
        let pixels = base.assumingMemoryBound(to: UInt8.self)
        let offset = 12 * CVPixelBufferGetBytesPerRow(frame) + 12 * 4
        return (0..<3).allSatisfy { abs(Int(pixels[offset + $0]) - Int(color[$0])) <= 30 }
    }

    private func meanWhiteInkDensity(_ frames: [CVPixelBuffer]) throws -> Double {
        XCTAssertFalse(frames.isEmpty)
        guard !frames.isEmpty else { return 0 }
        return try frames.map(annulusWhiteInkDensity).reduce(0, +) / Double(frames.count)
    }

    private func assertCameraCenter(_ frame: CVPixelBuffer) throws {
        XCTAssertEqual(CVPixelBufferLockBaseAddress(frame, .readOnly), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
        let pixels = try XCTUnwrap(CVPixelBufferGetBaseAddress(frame)).assumingMemoryBound(to: UInt8.self)
        let offset = (CVPixelBufferGetHeight(frame) - 1 - 192) * CVPixelBufferGetBytesPerRow(frame) + 320 * 4
        for channel in 0..<3 {
            XCTAssertEqual(Double(pixels[offset + channel]), Double(cameraColor[channel]), accuracy: 30,
                "The final camera image must remain after the live camera frame is cleared")
        }
    }

    private func annulusWhiteInkDensity(_ frame: CVPixelBuffer) throws -> Double {
        try whiteInkDensity(frame, innerRadius: 103, outerRadius: 132)
    }

    private func whiteTipDensity(_ frame: CVPixelBuffer) throws -> Double {
        try whiteInkDensity(frame, innerRadius: 100, outerRadius: 103)
    }

    private func allRingWhiteDensity(_ frame: CVPixelBuffer) throws -> Double {
        try whiteInkDensity(frame, innerRadius: 99, outerRadius: 136)
    }

    /// Measures light added above the gray screen, so black strokes cannot satisfy the test.
    /// A small compression margin discards H.264 noise while preserving subpixel white tips.
    private func whiteInkDensity(_ frame: CVPixelBuffer, innerRadius: Double,
                                 outerRadius: Double) throws -> Double {
        XCTAssertEqual(CVPixelBufferLockBaseAddress(frame, .readOnly), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
        let pixels = try XCTUnwrap(CVPixelBufferGetBaseAddress(frame)).assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRow(frame)
        let noiseFloor = Double(background[0]) + 8
        let whiteRange = 255 - noiseFloor
        var ink: Double = 0
        var total = 0
        for y in 56..<328 {
            for x in 184..<456 {
                let distance = hypot(Double(x) + 0.5 - 320, Double(y) + 0.5 - 192)
                guard distance >= innerRadius, distance <= outerRadius else { continue }
                let offset = (CVPixelBufferGetHeight(frame) - 1 - y) * stride + x * 4
                let luminance = (0..<3).map { Double(pixels[offset + $0]) }.reduce(0, +) / 3
                ink += min(1, max(0, (luminance - noiseFloor) / whiteRange))
                total += 1
            }
        }
        XCTAssertGreaterThan(total, 1_000)
        return ink / Double(max(1, total))
    }

    private func assertScreenOnly(_ frame: CVPixelBuffer) throws {
        XCTAssertEqual(CVPixelBufferLockBaseAddress(frame, .readOnly), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
        let pixels = try XCTUnwrap(CVPixelBufferGetBaseAddress(frame)).assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRow(frame)
        var largestDifference = 0
        for y in 0..<CVPixelBufferGetHeight(frame) {
            for x in 0..<CVPixelBufferGetWidth(frame) {
                // The phase marker is intentionally colored; include an encoding margin around it.
                guard x >= 40 || y >= 40 else { continue }
                let offset = y * stride + x * 4
                for channel in 0..<3 {
                    largestDifference = max(largestDifference,
                        abs(Int(pixels[offset + channel]) - Int(background[channel])))
                }
            }
        }
        XCTAssertLessThanOrEqual(largestDifference, 30,
            "Camera Off must leave no camera or reactive ring in any saved screen pixel")
    }

    private func screenFrame(marker: [UInt8]) throws -> CVPixelBuffer {
        let frame = try solidFrame(width: 640, height: 480, color: background)
        XCTAssertEqual(CVPixelBufferLockBaseAddress(frame, []), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(frame, []) }
        let pixels = try XCTUnwrap(CVPixelBufferGetBaseAddress(frame)).assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRow(frame)
        for y in 0..<32 {
            for x in 0..<32 {
                for channel in 0..<4 { pixels[y * stride + x * 4 + channel] = marker[channel] }
            }
        }
        return frame
    }

    private func solidFrame(width: Int, height: Int, color: [UInt8]) throws -> CVPixelBuffer {
        var result: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA,
            [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary, &result), kCVReturnSuccess)
        let frame = try XCTUnwrap(result)
        XCTAssertEqual(CVPixelBufferLockBaseAddress(frame, []), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(frame, []) }
        let pixels = try XCTUnwrap(CVPixelBufferGetBaseAddress(frame)).assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRow(frame)
        for y in 0..<height {
            for x in 0..<width {
                for channel in 0..<4 { pixels[y * stride + x * 4 + channel] = color[channel] }
            }
        }
        return frame
    }

    private func audioFrame(at timestamp: CMTime, channels: UInt32,
                            amplitude: Float = 0.7) throws -> CMSampleBuffer {
        let frameCount = 960
        let bytesPerFrame = channels * 4
        var stream = AudioStreamBasicDescription(mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: bytesPerFrame, mFramesPerPacket: 1, mBytesPerFrame: bytesPerFrame,
            mChannelsPerFrame: channels, mBitsPerChannel: 32, mReserved: 0)
        var format: CMAudioFormatDescription?
        XCTAssertEqual(CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &stream,
            layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil,
            extensions: nil, formatDescriptionOut: &format), noErr)
        var block: CMBlockBuffer?
        let byteCount = frameCount * Int(bytesPerFrame)
        XCTAssertEqual(CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault,
            memoryBlock: nil, blockLength: byteCount, blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil, offsetToData: 0, dataLength: byteCount,
            flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block), noErr)
        let dataBlock = try XCTUnwrap(block)
        var pointer: UnsafeMutablePointer<Int8>?
        XCTAssertEqual(CMBlockBufferGetDataPointer(dataBlock, atOffset: 0, lengthAtOffsetOut: nil,
            totalLengthOut: nil, dataPointerOut: &pointer), noErr)
        try XCTUnwrap(pointer).withMemoryRebound(to: Float.self, capacity: frameCount * Int(channels)) { values in
            for frame in 0..<frameCount {
                let value = sin(Float(frame) / 48_000 * 440 * 2 * .pi) * amplitude
                for channel in 0..<Int(channels) { values[frame * Int(channels) + channel] = value }
            }
        }
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48_000),
            presentationTimeStamp: timestamp, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        XCTAssertEqual(CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: dataBlock,
            formatDescription: try XCTUnwrap(format), sampleCount: frameCount, sampleTimingEntryCount: 1,
            sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil,
            sampleBufferOut: &sample), noErr)
        return try XCTUnwrap(sample)
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HorusAudioReactiveExportTests-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private final class StopTailReadinessGate: @unchecked Sendable {
        private let lock = NSLock()
        private let declinedAttempts: Int
        private var ready = true
        private var attempts = 0

        init(declinedAttempts: Int = 0) {
            self.declinedAttempts = declinedAttempts
        }

        var attemptCount: Int {
            lock.lock()
            defer { lock.unlock() }
            return attempts
        }

        func setReady(_ value: Bool) {
            lock.lock()
            ready = value
            lock.unlock()
        }

        func isReady() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            attempts += 1
            return ready && attempts > declinedAttempts
        }
    }
}
