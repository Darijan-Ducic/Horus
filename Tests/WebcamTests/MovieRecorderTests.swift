import AVFoundation
import CoreVideo
import XCTest
@testable import Webcam

@MainActor
final class MovieRecorderTests: XCTestCase {
    func testSyntheticScreenProducesReadableH264Movie() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let camera = CameraService()
        let url = try await record(camera: camera, in: directory)

        XCTAssertFalse(camera.isRunning)
        XCTAssertTrue(url.lastPathComponent.hasPrefix("Webcam "))
        XCTAssertEqual(url.pathExtension, "mp4")
        XCTAssertFalse(url.lastPathComponent.hasPrefix("."))
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        XCTAssertGreaterThan((attributes[.size] as? NSNumber)?.intValue ?? 0, 0)
        XCTAssertEqual(try contents(directory).map(\.lastPathComponent), [url.lastPathComponent])

        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        let track = try XCTUnwrap(tracks.first)
        let size = try await track.load(.naturalSize)
        let duration = try await asset.load(.duration)
        let descriptions = try await track.load(.formatDescriptions)
        XCTAssertEqual(tracks.count, 1)
        XCTAssertTrue(audioTracks.isEmpty)
        XCTAssertEqual(size, CGSize(width: 320, height: 180))
        XCTAssertGreaterThan(duration.seconds, 0.2)
        XCTAssertLessThan(duration.seconds, 5)
        XCTAssertEqual(CMFormatDescriptionGetMediaSubType(try XCTUnwrap(descriptions.first)), kCMVideoCodecType_H264)

        let reader = try AVAssetReader(asset: asset)
        defer { reader.cancelReading() }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        XCTAssertTrue(reader.canAdd(output))
        reader.add(output)
        XCTAssertTrue(reader.startReading(), reader.error?.localizedDescription ?? "Reader did not start")
        let sample = try XCTUnwrap(output.copyNextSampleBuffer(), reader.error?.localizedDescription ?? "No decoded frame")
        let frame = try XCTUnwrap(CMSampleBufferGetImageBuffer(sample))
        XCTAssertEqual(CVPixelBufferGetWidth(frame), 320)
        XCTAssertEqual(CVPixelBufferGetHeight(frame), 180)
        XCTAssertEqual(CVPixelBufferLockBaseAddress(frame, .readOnly), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
        let pixels = try XCTUnwrap(CVPixelBufferGetBaseAddress(frame)).assumingMemoryBound(to: UInt8.self)
        let center = 90 * CVPixelBufferGetBytesPerRow(frame) + 160 * 4
        // H.264 conversion is lossy; compare decoded content with a small channel tolerance.
        XCTAssertEqual(Double(pixels[center]), 20, accuracy: 25)
        XCTAssertEqual(Double(pixels[center + 1]), 45, accuracy: 25)
        XCTAssertEqual(Double(pixels[center + 2]), 220, accuracy: 25)
    }

    func testFinishingWithoutFramesFailsAndLeavesNoFile() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let recorder = try makeRecorder(camera: CameraService(), in: directory)
        recorder.begin()
        switch await recorder.finish() {
        case .success: XCTFail("A movie without frames must fail")
        case .failure(let error): XCTAssertFalse(error.localizedDescription.isEmpty)
        }
        XCTAssertTrue(try contents(directory).isEmpty)
    }

    func testCancelRemovesStartedPartialMovieAndPreservesOtherFiles() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let unrelated = directory.appendingPathComponent(".unrelated-recording.mp4.sb-keep")
        try Data("keep".utf8).write(to: unrelated)
        let frame = try solidFrame()
        let recorder = try makeRecorder(camera: CameraService(), in: directory)
        recorder.acceptScreenFrame(frame)
        recorder.begin()
        do {
            try await Task.sleep(for: .milliseconds(300))
            XCTAssertTrue(try contents(directory).contains {
                $0.lastPathComponent.hasPrefix(".") && $0.pathExtension == "mp4"
            })
        } catch {
            await recorder.cancel()
            throw error
        }
        await recorder.cancel()
        let remaining = try contents(directory)
        XCTAssertEqual(remaining.map(\.lastPathComponent), [unrelated.lastPathComponent],
                       "Cancellation must remove its own files and preserve unrelated files")
        XCTAssertEqual(try Data(contentsOf: unrelated), Data("keep".utf8))
    }

    func testSequentialRecordersProduceDistinctFinalMovies() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let camera = CameraService()
        let first = try await record(camera: camera, in: directory)
        let second = try await record(camera: camera, in: directory)
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(Set(try contents(directory).map(\.lastPathComponent)),
                       Set([first.lastPathComponent, second.lastPathComponent]))
        XCTAssertFalse(camera.isRunning)
    }

    private func record(camera: CameraService, in directory: URL) async throws -> URL {
        let frame = try solidFrame()
        let recorder = try makeRecorder(camera: camera, in: directory)
        recorder.acceptScreenFrame(frame)
        recorder.begin()
        do {
            try await Task.sleep(for: .milliseconds(300))
            recorder.pause()
            return try await recorder.finish().get()
        } catch {
            await recorder.cancel()
            throw error
        }
    }

    private func makeRecorder(camera: CameraService, in directory: URL) throws -> MovieRecorder {
        try MovieRecorder(width: 320, height: 180, camera: camera, rect: .zero,
                          shape: .rounded, microphone: false, systemAudio: false,
                          outputDirectory: directory)
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("WebcamTests-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func contents(_ directory: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    }

    private func solidFrame() throws -> CVPixelBuffer {
        var result: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, 320, 180, kCVPixelFormatType_32BGRA,
                                         [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary,
                                         &result), kCVReturnSuccess)
        let buffer = try XCTUnwrap(result)
        XCTAssertEqual(CVPixelBufferLockBaseAddress(buffer, []), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let pixels = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer)).assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<180 {
            for x in 0..<320 {
                let index = y * stride + x * 4
                pixels[index] = 20
                pixels[index + 1] = 45
                pixels[index + 2] = 220
                pixels[index + 3] = 255
            }
        }
        return buffer
    }
}
