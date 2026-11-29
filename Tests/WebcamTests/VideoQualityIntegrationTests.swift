import AVFoundation
import CoreVideo
import XCTest
@testable import Horus

/// Real H.264/AAC encoders receive only generated pixels and PCM; no capture device is opened.
@MainActor
final class VideoQualityIntegrationTests: XCTestCase {
    func testRetinaScreenOnlyProducesDetailedReadableH264AndReportsCadence() async throws {
        try await measureRetinaRecording(cameraOverlay: false)
    }

    func testRetinaCameraCompositeProducesDetailedReadableH264AndReportsCadence() async throws {
        try await measureRetinaRecording(cameraOverlay: true)
    }

    func testDroppedVideoTicksKeepTheirElapsedPresentationTimeGap() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let camera = CameraService()
        let recorder = try makeRecorder(camera: camera, in: directory)
        let gate = ReadinessGate()
        recorder.videoReadinessForTesting = { gate.isReady() }
        recorder.acceptScreenFrame(try detailedFrame(width: 320, height: 180))
        recorder.begin()
        do {
            try await waitForVideoFrames(3, from: recorder)
            gate.setReady(false)
            await drain(recorder)
            let blockedCount = await recorder.videoFrameCountForTesting()
            let blockedAt = hostTime()
            try await Task.sleep(for: .milliseconds(400))
            let resumedAt = hostTime()
            let countWhileBlocked = await recorder.videoFrameCountForTesting()
            XCTAssertEqual(countWhileBlocked, blockedCount, "The readiness seam must actually drop video ticks")
            gate.setReady(true)
            try await waitForVideoFrames(blockedCount + 3, from: recorder)
            recorder.pause()
            let url = try await recorder.finish().get()
            let summary = try await inspectVideo(url, expectedSize: CGSize(width: 320, height: 180))
            let blockedDuration = CMTimeSubtract(resumedAt, blockedAt).seconds
            XCTAssertGreaterThan(summary.maximumGap, blockedDuration - 0.05,
                                 "Dropped ticks must leave a real-time PTS gap instead of speeding up playback")
            XCTAssertGreaterThan(summary.assetDuration, blockedDuration,
                                 "Recording duration must include time spent dropping frames")
            XCTAssertNil(recorder.warningMessage)
            XCTAssertFalse(camera.isRunning)
        } catch {
            await recorder.cancel()
            throw error
        }
    }

    func testStoppingWithVideoBlockedPreservesElapsedVideoAndAudibleAudioTail() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let camera = CameraService()
        let recorder = try makeRecorder(camera: camera, in: directory, systemAudio: true)
        let gate = ReadinessGate()
        let finalGate = FinalReadinessGate()
        recorder.videoReadinessForTesting = { gate.isReady() }
        recorder.finalVideoReadinessForTesting = { finalGate.isReady() }
        recorder.acceptScreenFrame(try detailedFrame(width: 320, height: 180))
        recorder.begin()
        do {
            try await waitForVideoFrames(3, from: recorder)
            gate.setReady(false)
            await drain(recorder)
            let blockedCount = await recorder.videoFrameCountForTesting()
            let blockedAt = hostTime()
            // Audio continues while video is saturated, including the final stop render.
            for _ in 0..<20 {
                recorder.acceptAudioFrameForTesting(try tone(at: hostTime()), microphone: false)
                try await Task.sleep(for: .milliseconds(20))
            }
            await drain(recorder)
            let stoppedAt = hostTime()
            recorder.pause()
            let url = try await recorder.finish().get()
            let finalCount = await recorder.videoFrameCountForTesting()
            XCTAssertEqual(finalCount, blockedCount + 1,
                           "Finalization must drain exactly one image after the blocked stop tick")
            XCTAssertGreaterThanOrEqual(finalGate.attemptCount, 4,
                "Finalization must retry three declined renders before extending the last image")
            let summary = try await inspectVideo(url, expectedSize: CGSize(width: 320, height: 180))
            let blockedDuration = CMTimeSubtract(stoppedAt, blockedAt).seconds
            XCTAssertGreaterThan(summary.assetDuration, blockedDuration - 0.03,
                                 "The MP4 must retain elapsed time after its last accepted video frame")
            XCTAssertGreaterThan(summary.videoDuration, blockedDuration - 0.03,
                                 "The final image must cover the blocked tail rather than ending early")
            let audibleEnd = try await lastAudibleTime(in: url)
            XCTAssertGreaterThan(audibleEnd, blockedDuration - 0.06,
                                 "Video backpressure at stop must not trim the later captured audio")
            XCTAssertNil(recorder.warningMessage)
            XCTAssertFalse(camera.isRunning)
        } catch {
            await recorder.cancel()
            throw error
        }
    }

    private func measureRetinaRecording(cameraOverlay: Bool) async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let size = CGSize(width: 2940, height: 1912)
        let camera = CameraService()
        let cameraFrame = try detailedFrame(width: 640, height: 480)
        let effect = cameraOverlay ? CameraEffectState() : nil
        let recorder = try MovieRecorder(width: Int(size.width), height: Int(size.height), camera: camera,
            rect: CGRect(x: 0.68, y: 0.05, width: 440 / size.width, height: 440 / size.height), shape: .circle,
            microphone: cameraOverlay, systemAudio: false, outputDirectory: directory,
            cameraFrameProvider: { cameraFrame }, cameraEnabled: cameraOverlay, cameraEffectState: effect)
        recorder.acceptScreenFrame(try detailedFrame(width: Int(size.width), height: Int(size.height)))
        recorder.begin()
        do {
            try await waitForVideoFrames(3, from: recorder)
            // A two-second measurement follows startup/warmup. Cadence is reported, never
            // required to meet a machine-dependent floor on loaded development machines.
            let end = ContinuousClock.now.advanced(by: .milliseconds(2500))
            while ContinuousClock.now < end {
                if cameraOverlay {
                    recorder.acceptAudioFrameForTesting(try tone(at: hostTime()), microphone: true)
                }
                try await Task.sleep(for: .milliseconds(20))
            }
            if let effect { XCTAssertGreaterThan(effect.snapshot().level, 0.2) }
            recorder.pause()
            await drain(recorder)
            if let effect { XCTAssertEqual(effect.snapshot().level, 0, "Stop must clear the native ring while saving") }
            let url = try await recorder.finish().get()
            let summary = try await inspectVideo(url, expectedSize: size)
            let lastTime = try XCTUnwrap(summary.presentationTimes.last)
            let measuredTimes = summary.presentationTimes.filter { $0 >= lastTime - 2 }
            let span = (measuredTimes.last ?? 0) - (measuredTimes.first ?? 0)
            let fps = span > 0 ? Double(max(0, measuredTimes.count - 1)) / span : 0
            let gaps = zip(measuredTimes.dropFirst(), measuredTimes).map { $0.0 - $0.1 }
            print(String(format: "Horus synthetic Retina %@: decoded %.2f fps, max PTS gap %.4f s, %d frames (%dx%d)",
                         cameraOverlay ? "camera overlay" : "screen only", fps, gaps.max() ?? 0,
                         measuredTimes.count, Int(size.width), Int(size.height)))
            XCTAssertGreaterThan(summary.presentationTimes.count, 2)
            XCTAssertGreaterThan(summary.assetDuration, 2)
            XCTAssertNil(recorder.warningMessage)
            XCTAssertFalse(camera.isRunning)
            XCTAssertFalse(camera.isStarting)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [url.lastPathComponent])
        } catch {
            await recorder.cancel()
            throw error
        }
    }

    private struct VideoSummary {
        let presentationTimes: [Double]
        let assetDuration: Double
        let videoDuration: Double

        var maximumGap: Double {
            zip(presentationTimes.dropFirst(), presentationTimes).map { $0.0 - $0.1 }.max() ?? 0
        }
    }

    private func inspectVideo(_ url: URL, expectedSize: CGSize) async throws -> VideoSummary {
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        XCTAssertEqual(tracks.count, 1)
        let track = try XCTUnwrap(tracks.first)
        let naturalSize = try await track.load(.naturalSize)
        let duration = try await asset.load(.duration)
        let videoRange = try await track.load(.timeRange)
        let descriptions = try await track.load(.formatDescriptions)
        XCTAssertEqual(naturalSize, expectedSize)
        XCTAssertEqual(CMFormatDescriptionGetMediaSubType(try XCTUnwrap(descriptions.first)), kCMVideoCodecType_H264)
        let reader = try AVAssetReader(asset: asset)
        defer { reader.cancelReading() }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        output.alwaysCopiesSampleData = false
        XCTAssertTrue(reader.canAdd(output))
        reader.add(output)
        XCTAssertTrue(reader.startReading(), reader.error?.localizedDescription ?? "Video decoder did not start")
        var times: [Double] = []
        while let sample = output.copyNextSampleBuffer() {
            try autoreleasepool {
                let frame = try XCTUnwrap(CMSampleBufferGetImageBuffer(sample))
                XCTAssertEqual(CVPixelBufferGetWidth(frame), Int(expectedSize.width))
                XCTAssertEqual(CVPixelBufferGetHeight(frame), Int(expectedSize.height))
                if times.isEmpty { try assertScreenDetail(frame) }
                let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                XCTAssertTrue(time.isFinite)
                times.append(time)
            }
        }
        XCTAssertEqual(reader.status, .completed, reader.error?.localizedDescription ?? "Video decode incomplete")
        XCTAssertFalse(times.isEmpty)
        return VideoSummary(presentationTimes: times.sorted(), assetDuration: duration.seconds,
                            videoDuration: videoRange.duration.seconds)
    }

    private func lastAudibleTime(in url: URL) async throws -> Double {
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(tracks.count, 1)
        let track = try XCTUnwrap(tracks.first)
        let descriptions = try await track.load(.formatDescriptions)
        XCTAssertEqual(CMFormatDescriptionGetMediaSubType(try XCTUnwrap(descriptions.first)), kAudioFormatMPEG4AAC)
        let reader = try AVAssetReader(asset: asset)
        defer { reader.cancelReading() }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMIsFloatKey: true,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsNonInterleaved: false
        ])
        XCTAssertTrue(reader.canAdd(output))
        reader.add(output)
        XCTAssertTrue(reader.startReading(), reader.error?.localizedDescription ?? "Audio decoder did not start")
        var lastAudible = -Double.infinity
        while let sample = output.copyNextSampleBuffer() {
            let description = try XCTUnwrap(CMSampleBufferGetFormatDescription(sample))
            let stream = try XCTUnwrap(CMAudioFormatDescriptionGetStreamBasicDescription(description)).pointee
            let block = try XCTUnwrap(CMSampleBufferGetDataBuffer(sample))
            let length = CMBlockBufferGetDataLength(block)
            var values = [Float](repeating: 0, count: length / MemoryLayout<Float>.size)
            let status = values.withUnsafeMutableBytes {
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: $0.baseAddress!)
            }
            XCTAssertEqual(status, noErr)
            let channels = Int(stream.mChannelsPerFrame)
            let origin = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            for index in stride(from: 0, to: values.count, by: max(1, channels)) where abs(values[index]) > 0.02 {
                lastAudible = origin + Double(index / max(1, channels)) / stream.mSampleRate
            }
        }
        XCTAssertEqual(reader.status, .completed, reader.error?.localizedDescription ?? "Audio decode incomplete")
        return lastAudible
    }

    private func makeRecorder(camera: CameraService, in directory: URL,
                              systemAudio: Bool = false) throws -> MovieRecorder {
        try MovieRecorder(width: 320, height: 180, camera: camera, rect: .zero,
                          shape: .circle, microphone: false, systemAudio: systemAudio,
                          outputDirectory: directory, cameraEnabled: false)
    }

    private func waitForVideoFrames(_ minimum: Int, from recorder: MovieRecorder) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(30))
        while await recorder.videoFrameCountForTesting() < minimum {
            guard ContinuousClock.now < deadline else {
                throw NSError(domain: "VideoQualityIntegrationTests.frameTimeout", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "Timed out waiting for \(minimum) encoded video frames"
                ])
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func drain(_ recorder: MovieRecorder) async {
        await withCheckedContinuation { continuation in
            recorder.queue.async { continuation.resume() }
        }
    }

    private func hostTime() -> CMTime { CMClockGetTime(CMClockGetHostTimeClock()) }

    private func detailedFrame(width: Int, height: Int) throws -> CVPixelBuffer {
        var result: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA,
            [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary, &result), kCVReturnSuccess)
        let frame = try XCTUnwrap(result)
        XCTAssertEqual(CVPixelBufferLockBaseAddress(frame, []), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(frame, []) }
        let pixels = try XCTUnwrap(CVPixelBufferGetBaseAddress(frame)).assumingMemoryBound(to: UInt32.self)
        let rowStride = CVPixelBufferGetBytesPerRow(frame) / MemoryLayout<UInt32>.size
        for y in 0..<height {
            for x in 0..<width {
                let shade: UInt32 = ((x / 8) ^ (y / 8)) & 1 == 0 ? 55 : 200
                // Eight-pixel tiles and one-pixel lines provide desktop-like fine detail.
                pixels[y * rowStride + x] = (x % 64 == 0 || y % 64 == 0)
                    ? 0xFF30A0E0 : 0xFF000000 | (shade << 16) | (shade << 8) | shade
            }
        }
        return frame
    }

    private func assertScreenDetail(_ frame: CVPixelBuffer) throws {
        XCTAssertEqual(CVPixelBufferLockBaseAddress(frame, .readOnly), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
        let pixels = try XCTUnwrap(CVPixelBufferGetBaseAddress(frame)).assumingMemoryBound(to: UInt8.self)
        let row = 4 * CVPixelBufferGetBytesPerRow(frame)
        let dark = pixels[row + 4 * 4 + 1]
        let bright = pixels[row + 12 * 4 + 1]
        XCTAssertGreaterThan(Int(bright) - Int(dark), 70,
                             "Decoded H.264 must preserve the generated screen's eight-pixel detail")
    }

    private func tone(at time: CMTime) throws -> CMSampleBuffer {
        let frames = 960, channels = 2
        var stream = AudioStreamBasicDescription(mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8,
            mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
        var format: CMAudioFormatDescription?
        XCTAssertEqual(CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &stream,
            layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil,
            extensions: nil, formatDescriptionOut: &format), noErr)
        var block: CMBlockBuffer?
        let length = frames * channels * MemoryLayout<Float>.size
        XCTAssertEqual(CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil,
            blockLength: length, blockAllocator: kCFAllocatorDefault, customBlockSource: nil,
            offsetToData: 0, dataLength: length, flags: kCMBlockBufferAssureMemoryNowFlag,
            blockBufferOut: &block), noErr)
        let data = try XCTUnwrap(block)
        var values = [Float](repeating: 0, count: frames * channels)
        for frame in 0..<frames {
            let value = Float(sin(2 * Double.pi * 1_000 * Double(frame) / 48_000) * 0.15)
            values[frame * channels] = value
            values[frame * channels + 1] = value
        }
        let copyStatus = values.withUnsafeBytes {
            CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: data,
                                          offsetIntoDestination: 0, dataLength: length)
        }
        XCTAssertEqual(copyStatus, noErr)
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48_000),
                                       presentationTimeStamp: time, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        XCTAssertEqual(CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: data,
            formatDescription: try XCTUnwrap(format), sampleCount: frames, sampleTimingEntryCount: 1,
            sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil,
            sampleBufferOut: &sample), noErr)
        return try XCTUnwrap(sample)
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HorusVideoQualityTests-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private final class ReadinessGate: @unchecked Sendable {
        private let lock = NSLock()
        private var ready = true

        func setReady(_ value: Bool) {
            lock.lock()
            ready = value
            lock.unlock()
        }

        func isReady() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            return ready
        }
    }

    private final class FinalReadinessGate: @unchecked Sendable {
        private let lock = NSLock()
        private var attempts = 0

        var attemptCount: Int {
            lock.lock()
            defer { lock.unlock() }
            return attempts
        }

        func isReady() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            attempts += 1
            return attempts > 3
        }
    }
}
