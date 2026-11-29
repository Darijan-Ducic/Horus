import AVFoundation
import CoreVideo
import XCTest
@testable import Horus

@MainActor
final class MovieRecorderTests: XCTestCase {
    func testSyntheticScreenProducesReadableH264Movie() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let camera = CameraService()
        let url = try await record(camera: camera, in: directory)

        XCTAssertFalse(camera.isRunning)
        XCTAssertTrue(url.lastPathComponent.hasPrefix("Horus "))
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

    func testFirstScreenFrameWaiterResolvesAfterSyntheticFrameWithoutWriting() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let recorder = try makeRecorder(camera: CameraService(), in: directory)
        var waiterFinished = false
        let waiter = Task {
            try await recorder.waitForFirstScreenFrame()
            waiterFinished = true
        }
        defer { waiter.cancel() }

        do {
            try await Task.sleep(for: .milliseconds(60))
            XCTAssertFalse(waiterFinished, "Readiness must wait for an actual screen frame.")
            let suppliedAt = ContinuousClock.now
            recorder.acceptScreenFrame(try solidFrame())
            try await waiter.value
            XCTAssertLessThan(suppliedAt.duration(to: ContinuousClock.now), .seconds(2),
                              "A supplied frame must resolve readiness before its missing-frame timeout.")
            let encodedFrames = await recorder.videoFrameCountForTesting()
            XCTAssertEqual(encodedFrames, 0)
            XCTAssertTrue(try contents(directory).isEmpty)
        } catch {
            waiter.cancel()
            await recorder.cancel()
            throw error
        }
        await recorder.cancel()
    }

    func testCancellingFirstScreenFrameWaiterReturnsPromptlyWithoutWriting() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let recorder = try makeRecorder(camera: CameraService(), in: directory)
        let waiter = Task { try await recorder.waitForFirstScreenFrame() }
        defer { waiter.cancel() }

        do {
            try await Task.sleep(for: .milliseconds(60))
            let cancelledAt = ContinuousClock.now
            waiter.cancel()
            do {
                try await waiter.value
                XCTFail("Cancelling screen readiness must throw CancellationError.")
            } catch is CancellationError {
                XCTAssertLessThan(cancelledAt.duration(to: ContinuousClock.now), .seconds(2),
                                  "Cancellation must not wait for the missing-frame timeout.")
            }
            let encodedFrames = await recorder.videoFrameCountForTesting()
            XCTAssertEqual(encodedFrames, 0)
        } catch {
            waiter.cancel()
            await recorder.cancel()
            throw error
        }
        await recorder.cancel()
        XCTAssertTrue(try contents(directory).isEmpty,
                      "Cancelling screen readiness must not publish a movie or leave a partial file.")
    }

    func testPreparedScreenAndAudioRemainUnencodedUntilRecordingBegins() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let recorder = try makeRecorder(camera: CameraService(), in: directory, microphone: true)
        recorder.acceptScreenFrame(try solidFrame())
        recorder.acceptAudioFrameForTesting(try audioFrame(), microphone: true)

        // This also drains both synthetic capture callbacks on the writer queue.
        let warmupFrames = await recorder.videoFrameCountForTesting()
        XCTAssertEqual(warmupFrames, 0, "Capture preparation must not encode countdown footage.")
        XCTAssertTrue(try contents(directory).isEmpty)

        recorder.begin()
        do {
            try await waitForVideoFrames(3, recorder: recorder)
            recorder.pause()
            let url = try await recorder.finish().get()
            let asset = AVURLAsset(url: url)
            let tracks = try await asset.loadTracks(withMediaType: .video)
            XCTAssertEqual(tracks.count, 1)
            XCTAssertEqual(try contents(directory).map(\.lastPathComponent), [url.lastPathComponent])
            let encodedFrames = await recorder.videoFrameCountForTesting()
            XCTAssertGreaterThanOrEqual(encodedFrames, 3)
        } catch {
            await recorder.cancel()
            throw error
        }
    }

    func testCancellingPreparedScreenAndAudioLeavesNoSavedMovie() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let recorder = try makeRecorder(camera: CameraService(), in: directory, microphone: true)
        recorder.acceptScreenFrame(try solidFrame())
        recorder.acceptAudioFrameForTesting(try audioFrame(), microphone: true)
        let warmupFrames = await recorder.videoFrameCountForTesting()
        XCTAssertEqual(warmupFrames, 0)

        await recorder.cancel()
        let finalFrames = await recorder.videoFrameCountForTesting()
        XCTAssertEqual(finalFrames, 0)
        XCTAssertTrue(try contents(directory).isEmpty,
                      "Cancelling capture preparation must not publish a movie or leave a partial file.")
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

    private func makeRecorder(camera: CameraService, in directory: URL,
                              microphone: Bool = false) throws -> MovieRecorder {
        try MovieRecorder(width: 320, height: 180, camera: camera, rect: .zero,
                          shape: .rounded, microphone: microphone, systemAudio: false,
                          outputDirectory: directory)
    }

    private func waitForVideoFrames(_ minimum: Int, recorder: MovieRecorder) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while await recorder.videoFrameCountForTesting() < minimum {
            guard ContinuousClock.now < deadline else {
                throw NSError(domain: "MovieRecorderTests.frameTimeout", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "Timed out waiting for \(minimum) encoded video frames"
                ])
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func audioFrame() throws -> CMSampleBuffer {
        let frames = 480
        var stream = AudioStreamBasicDescription(mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4,
            mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0)
        var format: CMAudioFormatDescription?
        XCTAssertEqual(CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &stream,
            layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil,
            extensions: nil, formatDescriptionOut: &format), noErr)
        let samples = [Float](repeating: 0.25, count: frames)
        var block: CMBlockBuffer?
        let byteCount = frames * MemoryLayout<Float>.size
        XCTAssertEqual(CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil,
            blockLength: byteCount, blockAllocator: kCFAllocatorDefault, customBlockSource: nil,
            offsetToData: 0, dataLength: byteCount, flags: kCMBlockBufferAssureMemoryNowFlag,
            blockBufferOut: &block), noErr)
        try samples.withUnsafeBytes { bytes in
            XCTAssertEqual(CMBlockBufferReplaceDataBytes(with: try XCTUnwrap(bytes.baseAddress),
                blockBuffer: try XCTUnwrap(block), offsetIntoDestination: 0, dataLength: byteCount), noErr)
        }
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48_000),
            presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        var result: CMSampleBuffer?
        XCTAssertEqual(CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: block,
            formatDescription: format, sampleCount: frames, sampleTimingEntryCount: 1,
            sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil,
            sampleBufferOut: &result), noErr)
        return try XCTUnwrap(result)
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("HorusTests-\(UUID())")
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
