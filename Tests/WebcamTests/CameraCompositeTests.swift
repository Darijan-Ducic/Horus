import AVFoundation
import CoreVideo
import XCTest
@testable import Horus

@MainActor
final class CameraCompositeTests: XCTestCase {
    private let lowerRight = CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)
    private let blue: [UInt8] = [220, 30, 20, 255]
    private let red: [UInt8] = [20, 20, 230, 255]
    private let green: [UInt8] = [20, 230, 20, 255]

    func testCameraIsPlacedAtBottomRightAndMirroredHorizontally() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let camera = try cameraFrame()
        let url = try await record(camera: camera, shape: .rounded, in: directory)
        let frame = try await decodedFrames(url).last
        assertColor(frame, x: 180, y: 45, equals: green)
        assertColor(frame, x: 300, y: 45, equals: red)
        assertColor(frame, x: 80, y: 45, equals: blue)
        assertColor(frame, x: 240, y: 135, equals: blue)
    }

    func testCircleMaskPreservesBackgroundAtCornersAndCameraAtCenter() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let camera = try makeFrame(width: 160, height: 90) { _ in self.red }
        let url = try await record(camera: camera, shape: .circle, in: directory)
        let frame = try await decodedFrames(url).last
        assertColor(frame, x: 240, y: 45, equals: red)
        for point in [(168, 8), (312, 8), (168, 82), (312, 82)] {
            assertColor(frame, x: point.0, y: point.1, equals: blue)
        }
    }

    func testMovingOverlayChangesTheLastEncodedFrame() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let camera = try cameraFrame()
        let moved = CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5)
        let url = try await record(camera: camera, shape: .rounded, moveTo: moved, in: directory)
        let frames = try await decodedFrames(url)
        assertColor(frames.first, x: 200, y: 45, equals: green)
        assertColor(frames.first, x: 40, y: 135, equals: blue)
        assertColor(frames.last, x: 200, y: 45, equals: blue)
        assertColor(frames.last, x: 40, y: 135, equals: green)
    }

    func testLiveBorderResizeReachesBothLimitsAndReturnsToTheOriginalSavedCircle() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let display = CGRect(x: 0, y: 0, width: 960, height: 640)
        let initial = CGRect(x: 370, y: 210, width: 220, height: 220)
        let start = CGPoint(x: initial.maxX, y: initial.midY)
        let small = CameraResizeGeometry.resizedFace(initial, from: start,
            to: CGPoint(x: start.x - 50, y: start.y), within: display)
        let large = CameraResizeGeometry.resizedFace(initial, from: start,
            to: CGPoint(x: start.x + 70, y: start.y), within: display)
        let faces = [initial, small, large, initial]
        let colors: [[UInt8]] = [blue, green, [180, 180, 180, 255], [180, 20, 180, 255]]
        let screens = try colors.map { color in
            try makeFrame(width: 960, height: 640) { _ in color }
        }
        let camera = CameraService()
        let cameraFrame = try makeFrame(width: 192, height: 192) { _ in self.red }
        let recorder = try MovieRecorder(width: 960, height: 640, camera: camera,
            rect: OverlayGeometry.normalizedRect(panelFrame: initial, displayFrame: display),
            shape: .circle, microphone: false, systemAudio: false, outputDirectory: directory,
            cameraFrameProvider: { cameraFrame }, cameraEffectState: CameraEffectState())
        recorder.acceptScreenFrame(screens[0])
        recorder.begin()
        do {
            for index in faces.indices {
                let before = await recorder.videoFrameCountForTesting()
                recorder.updateOverlay(rect: OverlayGeometry.normalizedRect(panelFrame: faces[index],
                    displayFrame: display), shape: .circle)
                recorder.acceptScreenFrame(screens[index])
                let deadline = ContinuousClock.now.advanced(by: .seconds(30))
                while await recorder.videoFrameCountForTesting() < before + 10 {
                    guard ContinuousClock.now < deadline else { throw CancellationError() }
                    try await Task.sleep(for: .milliseconds(10))
                }
            }
            recorder.pause()
            let url = try await recorder.finish().get()
            let asset = AVURLAsset(url: url)
            let tracks = try await asset.loadTracks(withMediaType: .video)
            let track = try XCTUnwrap(tracks.first)
            let descriptions = try await track.load(.formatDescriptions)
            XCTAssertEqual(CMFormatDescriptionGetMediaSubType(try XCTUnwrap(descriptions.first)), kCMVideoCodecType_H264)
            let reader = try AVAssetReader(asset: asset)
            defer { reader.cancelReading() }
            let output = AVAssetReaderTrackOutput(track: track,
                outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
            reader.add(output)
            XCTAssertTrue(reader.startReading())
            var phases = Array(repeating: [CVPixelBuffer](), count: colors.count)
            while let sample = output.copyNextSampleBuffer(), let frame = CMSampleBufferGetImageBuffer(sample) {
                for index in colors.indices where matches(frame, x: 20, y: 600, color: colors[index]) {
                    phases[index].append(frame)
                }
            }
            XCTAssertEqual(reader.status, .completed)
            for index in faces.indices {
                XCTAssertGreaterThanOrEqual(phases[index].count, 5)
                for frame in phases[index].suffix(3) {
                    assertColor(frame, x: 480, y: 320, equals: red)
                    assertColor(frame, x: 570, y: 320, equals: index == 1 ? colors[index] : red)
                    assertColor(frame, x: 635, y: 320, equals: index == 2 ? red : colors[index])
                    // A point inside the target square but outside its circle stays screen-only.
                    let corner = Int(faces[index].width * 0.45)
                    assertColor(frame, x: 480 + corner, y: 320 + corner, equals: colors[index])
                }
            }
            XCTAssertNil(recorder.warningMessage)
            XCTAssertFalse(camera.isRunning)
        } catch {
            await recorder.cancel()
            throw error
        }
    }

    private func matches(_ frame: CVPixelBuffer, x: Int, y: Int, color: [UInt8]) -> Bool {
        guard CVPixelBufferLockBaseAddress(frame, .readOnly) == kCVReturnSuccess else { return false }
        defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(frame) else { return false }
        let offset = (CVPixelBufferGetHeight(frame) - 1 - y) * CVPixelBufferGetBytesPerRow(frame) + x * 4
        let pixels = base.assumingMemoryBound(to: UInt8.self)
        return (0..<3).allSatisfy { abs(Int(pixels[offset + $0]) - Int(color[$0])) <= 30 }
    }

    private func record(camera: CVPixelBuffer, shape: CameraShape, moveTo: CGRect? = nil,
                        in directory: URL) async throws -> URL {
        let background = try makeFrame(width: 320, height: 180) { _ in self.blue }
        let service = CameraService()
        let recorder = try MovieRecorder(width: 320, height: 180, camera: service,
                                         rect: lowerRight, shape: shape, microphone: false,
                                         systemAudio: false, outputDirectory: directory,
                                         cameraFrameProvider: { camera })
        recorder.acceptScreenFrame(background)
        recorder.begin()
        do {
            if let moveTo {
                try await Task.sleep(for: .milliseconds(200))
                recorder.updateOverlay(rect: moveTo, shape: shape)
                try await Task.sleep(for: .milliseconds(200))
            } else {
                try await Task.sleep(for: .milliseconds(300))
            }
            recorder.pause()
            let url = try await recorder.finish().get()
            XCTAssertFalse(service.isRunning)
            return url
        } catch {
            await recorder.cancel()
            throw error
        }
    }

    private func decodedFrames(_ url: URL) async throws -> (first: CVPixelBuffer, last: CVPixelBuffer) {
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let reader = try AVAssetReader(asset: asset)
        defer { reader.cancelReading() }
        let output = AVAssetReaderTrackOutput(track: try XCTUnwrap(tracks.first), outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        XCTAssertTrue(reader.canAdd(output))
        reader.add(output)
        XCTAssertTrue(reader.startReading(), reader.error?.localizedDescription ?? "Reader failed")
        var first: CVPixelBuffer?
        var last: CVPixelBuffer?
        while let sample = output.copyNextSampleBuffer() {
            let frame = try XCTUnwrap(CMSampleBufferGetImageBuffer(sample))
            if first == nil { first = frame }
            last = frame
        }
        XCTAssertEqual(reader.status, .completed, reader.error?.localizedDescription ?? "Decode incomplete")
        return (try XCTUnwrap(first), try XCTUnwrap(last))
    }

    /// Test coordinates are bottom-left; decoded BGRA memory stores the top row first.
    private func assertColor(_ frame: CVPixelBuffer, x: Int, y: Int, equals expected: [UInt8],
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(CVPixelBufferLockBaseAddress(frame, .readOnly), kCVReturnSuccess, file: file, line: line)
        defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
        guard let address = CVPixelBufferGetBaseAddress(frame) else {
            XCTFail("Decoded frame has no pixels", file: file, line: line)
            return
        }
        let row = CVPixelBufferGetHeight(frame) - 1 - y
        let offset = row * CVPixelBufferGetBytesPerRow(frame) + x * 4
        let pixels = address.assumingMemoryBound(to: UInt8.self)
        for channel in 0..<3 {
            XCTAssertEqual(Double(pixels[offset + channel]), Double(expected[channel]), accuracy: 30,
                           "BGRA channel \(channel) at (\(x), \(y))", file: file, line: line)
        }
    }

    private func cameraFrame() throws -> CVPixelBuffer {
        try makeFrame(width: 160, height: 90) { $0 < 80 ? self.red : self.green }
    }

    private func makeFrame(width: Int, height: Int, color: (Int) -> [UInt8]) throws -> CVPixelBuffer {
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
                let value = color(x)
                for channel in 0..<4 { pixels[y * stride + x * 4 + channel] = value[channel] }
            }
        }
        return buffer
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("HorusCompositeTests-\(UUID())")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
