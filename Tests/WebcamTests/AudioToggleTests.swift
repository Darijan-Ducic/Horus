import AVFoundation
import XCTest
@testable import Webcam

@MainActor
final class AudioToggleTests: XCTestCase {
    func testPreparedAudioInputsWithoutSamplesKeepFullScreenVideo() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("WebcamSilentAudioTests-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let camera = CameraService()
        let recorder = try MovieRecorder(width: 320, height: 180, camera: camera, rect: .zero,
            shape: .circle, microphone: true, systemAudio: true, outputDirectory: directory)
        recorder.setAudioEnabled(microphone: false, systemAudio: false)
        var pixelBuffer: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, 320, 180, kCVPixelFormatType_32BGRA,
            [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary, &pixelBuffer), kCVReturnSuccess)
        let frame = try XCTUnwrap(pixelBuffer)
        CVPixelBufferLockBaseAddress(frame, [])
        memset(try XCTUnwrap(CVPixelBufferGetBaseAddress(frame)), 64,
               CVPixelBufferGetBytesPerRow(frame) * CVPixelBufferGetHeight(frame))
        CVPixelBufferUnlockBaseAddress(frame, [])
        recorder.acceptScreenFrame(frame)
        recorder.begin()
        let url: URL
        do {
            // Prepared but unused audio tracks must not backpressure the real-time video writer.
            try await Task.sleep(for: .milliseconds(3_100))
            recorder.pause()
            url = try await recorder.finish().get()
        } catch {
            await recorder.cancel()
            throw error
        }
        XCTAssertNil(recorder.warningMessage)
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        XCTAssertGreaterThan(duration.seconds, 2.9)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertTrue(audio.isEmpty)
        let video = try await asset.loadTracks(withMediaType: .video)
        let reader = try AVAssetReader(asset: asset)
        defer { reader.cancelReading() }
        let output = AVAssetReaderTrackOutput(track: try XCTUnwrap(video.first), outputSettings: nil)
        reader.add(output)
        XCTAssertTrue(reader.startReading())
        var count = 0
        while output.copyNextSampleBuffer() != nil { count += 1 }
        XCTAssertEqual(reader.status, .completed)
        XCTAssertGreaterThan(count, 70)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [url.lastPathComponent])
    }

    func testIdleAudioSwitchesUpdatePreferencesWithoutRequestingMicrophonePermission() async throws {
        let permission = AVCaptureDevice.authorizationStatus(for: .audio)
        let engine = RecordingEngine()
        try await engine.setAudioEnabled(microphone: true, systemAudio: true)
        XCTAssertTrue(engine.microphoneEnabled)
        XCTAssertTrue(engine.systemAudioEnabled)
        try await engine.setAudioEnabled(microphone: false, systemAudio: true)
        XCTAssertFalse(engine.microphoneEnabled)
        XCTAssertTrue(engine.systemAudioEnabled)
        try await engine.setAudioEnabled(microphone: true, systemAudio: false)
        XCTAssertTrue(engine.microphoneEnabled)
        XCTAssertFalse(engine.systemAudioEnabled)
        XCTAssertFalse(engine.audioUpdateInProgress)
        XCTAssertEqual(engine.state, .idle)
        XCTAssertEqual(engine.elapsed, 0)
        XCTAssertNil(engine.errorMessage)
        XCTAssertEqual(AVCaptureDevice.authorizationStatus(for: .audio), permission)
    }
}
