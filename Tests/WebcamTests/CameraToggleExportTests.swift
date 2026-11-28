import AVFoundation
import CoreVideo
import XCTest
@testable import Horus

@MainActor
final class CameraToggleExportTests: XCTestCase {
    private let cameraRect = CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)
    private let blue: [UInt8] = [220, 30, 20, 255]
    private let red: [UInt8] = [20, 20, 230, 255]
    private let green: [UInt8] = [20, 230, 20, 255]
    private let purple: [UInt8] = [180, 20, 180, 255]
    private let yellow: [UInt8] = [20, 210, 210, 255]

    func testCameraDisabledAtStartKeepsEveryDecodedPixelScreenOnlyWhileFramesArrive() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let camera = CameraService()
        camera.installFrameForTesting(try solidFrame(width: 160, height: 90, color: red))
        let recorder = try makeRecorder(camera: camera, in: directory, cameraEnabled: false)
        recorder.acceptScreenFrame(try solidFrame(color: blue))
        recorder.begin()
        do {
            try await waitForVideoFrames(5, from: recorder)
            camera.installFrameForTesting(try solidFrame(width: 160, height: 90, color: green))
            let replacementStart = await recorder.videoFrameCountForTesting()
            try await waitForVideoFrames(replacementStart + 5, from: recorder)
            recorder.pause()
            let frames = try await decodedFrames(recorder.finish().get())
            XCTAssertGreaterThan(frames.count, 3)
            for frame in frames { assertSolidColor(frame, equals: blue) }
            XCTAssertNotNil(camera.latestPixelBuffer(), "Off must gate a frame that is still available")
            XCTAssertFalse(camera.isRunning, "Synthetic export must never open the camera")
        } catch {
            await recorder.cancel()
            throw error
        }
    }

    func testLiveCameraOnOffOnIsReflectedInSavedH264WithoutDiscardingScreen() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let camera = CameraService()
        camera.installFrameForTesting(try solidFrame(width: 160, height: 90, color: red))
        // Omitting the argument verifies the existing default remains Camera On.
        let recorder = try MovieRecorder(width: 320, height: 180, camera: camera, rect: cameraRect,
                                         shape: .circle, microphone: false, systemAudio: false,
                                         outputDirectory: directory)
        recorder.acceptScreenFrame(try solidFrame(color: blue))
        recorder.begin()
        do {
            try await waitForVideoFrames(5, from: recorder)
            recorder.setCameraEnabled(false)
            recorder.acceptScreenFrame(try solidFrame(color: purple))
            await drain(recorder)
            let offStart = await recorder.videoFrameCountForTesting()
            try await waitForVideoFrames(offStart + 5, from: recorder)
            // A new frame arriving while Off must not bring the camera back.
            camera.installFrameForTesting(try solidFrame(width: 160, height: 90, color: green))
            let replacementStart = await recorder.videoFrameCountForTesting()
            try await waitForVideoFrames(replacementStart + 5, from: recorder)
            // Mark the third screen phase while still Off; turning On resumes the current frame.
            recorder.acceptScreenFrame(try solidFrame(color: yellow))
            await drain(recorder)
            let onStart = await recorder.videoFrameCountForTesting()
            recorder.setCameraEnabled(true)
            try await waitForVideoFrames(onStart + 5, from: recorder)
            recorder.pause()
            let frames = try await decodedFrames(recorder.finish().get())
            let onBefore = frames.filter { isColor($0, x: 40, y: 135, equalTo: blue) }
            let off = frames.filter { isColor($0, x: 40, y: 135, equalTo: purple) }
            let onAfter = frames.filter { isColor($0, x: 40, y: 135, equalTo: yellow) }
            XCTAssertGreaterThan(onBefore.count, 2)
            XCTAssertGreaterThan(off.count, 2)
            XCTAssertGreaterThan(onAfter.count, 2)
            for frame in onBefore.prefix(3) { assertColor(frame, x: 240, y: 45, equals: red) }
            for frame in off { assertSolidColor(frame, equals: purple) }
            for frame in onAfter.suffix(3) { assertColor(frame, x: 240, y: 45, equals: green) }
            XCTAssertFalse(camera.isRunning)
        } catch {
            await recorder.cancel()
            throw error
        }
    }

    func testOffImmediatelyGatesAnAlreadyQueuedRenderWithRetainedCameraFrame() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let camera = CameraService()
        camera.installFrameForTesting(try solidFrame(width: 160, height: 90, color: red))
        let recorder = try makeRecorder(camera: camera, in: directory)
        recorder.acceptScreenFrame(try solidFrame(color: blue))
        recorder.begin()
        do {
            try await waitForVideoFrames(5, from: recorder)
            let disabledScreen = try solidFrame(color: purple)
            let release = DispatchSemaphore(value: 0)
            await withCheckedContinuation { continuation in
                recorder.queue.async {
                    continuation.resume()
                    release.wait()
                }
            }
            recorder.acceptScreenFrame(disabledScreen)
            // pause queues a final real render before Off. A queued/asynchronous gate would leak
            // the retained red camera into this final purple screen frame.
            recorder.pause()
            recorder.setCameraEnabled(false)
            release.signal()
            let frames = try await decodedFrames(recorder.finish().get())
            assertColor(try XCTUnwrap(frames.first), x: 240, y: 45, equals: red)
            assertSolidColor(try XCTUnwrap(frames.last), equals: purple)
            XCTAssertNotNil(camera.latestPixelBuffer())
            XCTAssertFalse(camera.isRunning)
        } catch {
            await recorder.cancel()
            throw error
        }
    }

    private func makeRecorder(camera: CameraService, in directory: URL,
                              cameraEnabled: Bool = true) throws -> MovieRecorder {
        try MovieRecorder(width: 320, height: 180, camera: camera, rect: cameraRect,
                          shape: .circle, microphone: false, systemAudio: false,
                          outputDirectory: directory, cameraEnabled: cameraEnabled)
    }

    private func drain(_ recorder: MovieRecorder) async {
        await withCheckedContinuation { continuation in
            recorder.queue.async { continuation.resume() }
        }
    }

    private func waitForVideoFrames(_ minimum: Int, from recorder: MovieRecorder) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(30))
        while await recorder.videoFrameCountForTesting() < minimum {
            guard ContinuousClock.now < deadline else {
                throw NSError(domain: "CameraToggleExportTests.frameTimeout", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "Timed out waiting for \(minimum) encoded video frames"
                ])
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

    private func assertColor(_ frame: CVPixelBuffer, x: Int, y: Int, equals expected: [UInt8],
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(isColor(frame, x: x, y: y, equalTo: expected),
                      "Expected BGRA \(expected) at (\(x), \(y))", file: file, line: line)
    }

    private func isColor(_ frame: CVPixelBuffer, x: Int, y: Int, equalTo expected: [UInt8]) -> Bool {
        guard CVPixelBufferLockBaseAddress(frame, .readOnly) == kCVReturnSuccess else { return false }
        defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(frame) else { return false }
        let pixels = base.assumingMemoryBound(to: UInt8.self)
        let offset = (CVPixelBufferGetHeight(frame) - 1 - y) * CVPixelBufferGetBytesPerRow(frame) + x * 4
        return (0..<3).allSatisfy { abs(Int(pixels[offset + $0]) - Int(expected[$0])) <= 30 }
    }

    private func assertSolidColor(_ frame: CVPixelBuffer, equals expected: [UInt8],
                                  file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(CVPixelBufferLockBaseAddress(frame, .readOnly), kCVReturnSuccess, file: file, line: line)
        defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(frame) else {
            return XCTFail("Decoded frame has no pixels", file: file, line: line)
        }
        let pixels = base.assumingMemoryBound(to: UInt8.self)
        var largestDifference = 0
        for y in 0..<CVPixelBufferGetHeight(frame) {
            for x in 0..<CVPixelBufferGetWidth(frame) {
                let offset = y * CVPixelBufferGetBytesPerRow(frame) + x * 4
                for channel in 0..<3 {
                    largestDifference = max(largestDifference, abs(Int(pixels[offset + channel]) - Int(expected[channel])))
                }
            }
        }
        XCTAssertLessThanOrEqual(largestDifference, 30,
                                 "Camera Off must preserve the screen across the entire frame", file: file, line: line)
    }

    private func solidFrame(width: Int = 320, height: Int = 180, color: [UInt8]) throws -> CVPixelBuffer {
        var result: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA,
                                         [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary,
                                         &result), kCVReturnSuccess)
        let buffer = try XCTUnwrap(result)
        XCTAssertEqual(CVPixelBufferLockBaseAddress(buffer, []), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let pixels = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer)).assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<height {
            for x in 0..<width {
                for channel in 0..<4 { pixels[y * stride + x * 4 + channel] = color[channel] }
            }
        }
        return buffer
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("HorusCameraToggleTests-\(UUID())")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
