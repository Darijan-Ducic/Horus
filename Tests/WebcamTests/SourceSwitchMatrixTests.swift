import AVFoundation
import CoreVideo
import XCTest
@testable import Horus

@MainActor
final class SourceSwitchMatrixTests: XCTestCase {
    private let screenColor: [UInt8] = [220, 30, 20, 255]
    private let cameraColor: [UInt8] = [20, 20, 230, 255]

    func testAllEightSourceSelectionsSurviveSavedH264AndAAC() async {
        for bits in 0..<8 {
            let sources = Sources(camera: bits & 4 != 0, microphone: bits & 2 != 0, system: bits & 1 != 0)
            do {
                try await verifySavedMovie(sources)
            } catch {
                XCTFail("\(sources): \(error)")
            }
        }
    }

    private struct Sources: CustomStringConvertible {
        let camera: Bool
        let microphone: Bool
        let system: Bool
        var description: String { "Camera=\(camera), Microphone=\(microphone), Mac Audio=\(system)" }
    }

    private func verifySavedMovie(_ sources: Sources) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("HorusSourceMatrix-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let camera = CameraService()
        // Keep a real frame available even in Off cases: a missing frame would hide a broken gate.
        camera.installFrameForTesting(try solidFrame(width: 160, height: 90, color: cameraColor))
        // RecordingEngine prepares both inputs so a source can be enabled during a recording.
        let recorder = try MovieRecorder(width: 320, height: 180, camera: camera,
            rect: CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5), shape: .circle,
            microphone: true, systemAudio: true, outputDirectory: directory, cameraEnabled: sources.camera)
        recorder.setAudioEnabled(microphone: sources.microphone, systemAudio: sources.system)
        recorder.acceptScreenFrame(try solidFrame(width: 320, height: 180, color: screenColor))
        recorder.begin()
        let url: URL
        do {
            // Core Image/encoder startup can be slow on a cold machine. Observe successful renders.
            try await waitForVideoFrames(3, recorder: recorder)
            let beforeAudio = await recorder.videoFrameCountForTesting()
            try await feedBothAudioRoutes(recorder)
            try await waitForVideoFrames(beforeAudio + 6, recorder: recorder)
            recorder.pause()
            url = try await recorder.finish().get()
        } catch {
            await recorder.cancel()
            throw error
        }
        XCTAssertEqual(url.pathExtension, "mp4", sources.description)
        XCTAssertNil(recorder.warningMessage, sources.description)
        XCTAssertNotNil(camera.latestPixelBuffer(), sources.description)
        XCTAssertFalse(camera.isRunning, "Synthetic tests must never open the camera: \(sources)")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path),
                       [url.lastPathComponent], "No temporary exports may remain: \(sources)")
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        XCTAssertTrue(duration.isNumeric && duration.seconds > 0.4, sources.description)
        try await verifyVideo(asset, sources: sources)
        try await verifyAudio(asset, sources: sources)
    }

    private func waitForVideoFrames(_ minimum: Int, recorder: MovieRecorder) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(30))
        while await recorder.videoFrameCountForTesting() < minimum {
            guard ContinuousClock.now < deadline else {
                throw NSError(domain: "SourceSwitchMatrixTests.frameTimeout", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "Timed out waiting for \(minimum) encoded video frames"
                ])
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func feedBothAudioRoutes(_ recorder: MovieRecorder) async throws {
        let anchor = CMClockGetTime(CMClockGetHostTimeClock())
        var cursor = 0
        for _ in 0..<24 {
            // Pace actual captured time, including scheduler delay, rather than assuming sleep length.
            try await Task.sleep(for: .milliseconds(20))
            let elapsed = CMTimeSubtract(CMClockGetTime(CMClockGetHostTimeClock()), anchor).seconds
            let end = max(cursor + 1, Int((elapsed * 48_000).rounded()))
            let time = CMTimeAdd(anchor, CMTime(value: Int64(cursor), timescale: 48_000))
            // Always deliver both callbacks, including disabled routes, to expose gate leakage.
            recorder.acceptAudioFrameForTesting(try tone(500, frames: cursor..<end, at: time), microphone: true)
            recorder.acceptAudioFrameForTesting(try tone(1_000, frames: cursor..<end, at: time), microphone: false)
            cursor = end
        }
        await withCheckedContinuation { continuation in
            recorder.queue.async { continuation.resume() }
        }
    }

    private func verifyVideo(_ asset: AVAsset, sources: Sources) async throws {
        let tracks = try await asset.loadTracks(withMediaType: .video)
        XCTAssertEqual(tracks.count, 1, sources.description)
        let track = try XCTUnwrap(tracks.first, sources.description)
        let descriptions = try await track.load(.formatDescriptions)
        XCTAssertEqual(CMFormatDescriptionGetMediaSubType(try XCTUnwrap(descriptions.first)),
                       kCMVideoCodecType_H264, sources.description)
        let reader = try AVAssetReader(asset: asset)
        defer { reader.cancelReading() }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        XCTAssertTrue(reader.canAdd(output), sources.description)
        reader.add(output)
        XCTAssertTrue(reader.startReading(), reader.error?.localizedDescription ?? sources.description)
        var count = 0
        while let sample = output.copyNextSampleBuffer() {
            let frame = try XCTUnwrap(CMSampleBufferGetImageBuffer(sample), sources.description)
            XCTAssertEqual(CVPixelBufferGetWidth(frame), 320, sources.description)
            XCTAssertEqual(CVPixelBufferGetHeight(frame), 180, sources.description)
            XCTAssertEqual(CVPixelBufferLockBaseAddress(frame, .readOnly), kCVReturnSuccess)
            defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
            let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(frame)).assumingMemoryBound(to: UInt8.self)
            let rowBytes = CVPixelBufferGetBytesPerRow(frame)
            func difference(x: Int, y: Int, expected: [UInt8]) -> Int {
                let offset = (179 - y) * rowBytes + x * 4
                var maximum = 0
                for channel in 0..<3 {
                    maximum = max(maximum, abs(Int(base[offset + channel]) - Int(expected[channel])))
                }
                return maximum
            }
            // The camera center changes only with Camera; screen pixels must survive every choice.
            XCTAssertLessThanOrEqual(difference(x: 240, y: 45,
                expected: sources.camera ? cameraColor : screenColor), 30, sources.description)
            for point in [(20, 20), (20, 160), (300, 160)] {
                XCTAssertLessThanOrEqual(difference(x: point.0, y: point.1, expected: screenColor),
                                         30, sources.description)
            }
            if !sources.camera {
                var maximumDifference = 0
                for y in 0..<180 {
                    for x in 0..<320 {
                        maximumDifference = max(maximumDifference, difference(x: x, y: y, expected: screenColor))
                    }
                }
                XCTAssertLessThanOrEqual(maximumDifference, 30,
                                         "Camera Off must leave every pixel screen-only: \(sources)")
            }
            count += 1
        }
        XCTAssertEqual(reader.status, .completed, reader.error?.localizedDescription ?? sources.description)
        XCTAssertGreaterThanOrEqual(count, 9, sources.description)
    }

    private func verifyAudio(_ asset: AVAsset, sources: Sources) async throws {
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertLessThanOrEqual(tracks.count, 1, "The final MP4 must have a single mixed track: \(sources)")
        if !sources.microphone && !sources.system && tracks.isEmpty { return }
        let track = try XCTUnwrap(tracks.first, "An enabled source must produce AAC audio: \(sources)")
        let descriptions = try await track.load(.formatDescriptions)
        XCTAssertEqual(CMFormatDescriptionGetMediaSubType(try XCTUnwrap(descriptions.first)),
                       kAudioFormatMPEG4AAC, sources.description)
        let reader = try AVAssetReader(asset: asset)
        defer { reader.cancelReading() }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMIsFloatKey: true,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsNonInterleaved: false
        ])
        XCTAssertTrue(reader.canAdd(output), sources.description)
        reader.add(output)
        XCTAssertTrue(reader.startReading(), reader.error?.localizedDescription ?? sources.description)
        var samples: [Float] = []
        while let sample = output.copyNextSampleBuffer() {
            let format = try XCTUnwrap(CMSampleBufferGetFormatDescription(sample))
            let stream = try XCTUnwrap(CMAudioFormatDescriptionGetStreamBasicDescription(format)).pointee
            XCTAssertEqual(stream.mSampleRate, 48_000, sources.description)
            XCTAssertEqual(stream.mChannelsPerFrame, 2, sources.description)
            let block = try XCTUnwrap(CMSampleBufferGetDataBuffer(sample))
            let length = CMBlockBufferGetDataLength(block)
            var values = [Float](repeating: 0, count: length / MemoryLayout<Float>.size)
            let status = values.withUnsafeMutableBytes {
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: $0.baseAddress!)
            }
            XCTAssertEqual(status, noErr, sources.description)
            for index in stride(from: 0, to: values.count, by: 2) { samples.append(values[index]) }
        }
        XCTAssertEqual(reader.status, .completed, reader.error?.localizedDescription ?? sources.description)
        XCTAssertFalse(samples.isEmpty, sources.description)
        if !sources.microphone && !sources.system {
            let rms = sqrt(samples.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(max(1, samples.count)))
            XCTAssertLessThan(rms, 0.004, "Both audio switches Off must save silence: \(sources)")
            return
        }
        let onset = try XCTUnwrap(samples.firstIndex { abs($0) > 0.01 }, sources.description)
        let lower = onset + 2_880 // Avoid AAC priming and the beginning of a packet.
        let upper = lower + 9_600 // 200 ms = whole cycles of both identification tones.
        guard upper <= samples.count else {
            return XCTFail("Not enough decoded audio to measure both sources: \(sources)")
        }
        let window = samples[lower..<upper]
        for (enabled, frequency, name) in [(sources.microphone, 500.0, "Microphone"),
                                          (sources.system, 1_000.0, "Mac Audio")] {
            let measured = amplitude(window, frequency: frequency)
            if enabled {
                XCTAssertGreaterThan(measured, 0.03, "\(name) must be audible: \(sources)")
            } else {
                XCTAssertLessThan(measured, 0.004, "\(name) Off must reject delivered PCM: \(sources)")
            }
        }
    }

    private func amplitude(_ samples: ArraySlice<Float>, frequency: Double) -> Double {
        var sine = 0.0, cosine = 0.0
        for (index, sample) in samples.enumerated() {
            let phase = 2 * Double.pi * frequency * Double(index) / 48_000
            sine += Double(sample) * sin(phase)
            cosine += Double(sample) * cos(phase)
        }
        return 2 * hypot(sine, cosine) / Double(samples.count)
    }

    private func tone(_ frequency: Double, frames: Range<Int>, at time: CMTime) throws -> CMSampleBuffer {
        var stream = AudioStreamBasicDescription(mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8,
            mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
        var format: CMAudioFormatDescription?
        XCTAssertEqual(CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &stream,
            layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil,
            extensions: nil, formatDescriptionOut: &format), noErr)
        var block: CMBlockBuffer?
        let length = frames.count * 2 * MemoryLayout<Float>.size
        XCTAssertEqual(CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil,
            blockLength: length, blockAllocator: kCFAllocatorDefault, customBlockSource: nil,
            offsetToData: 0, dataLength: length, flags: kCMBlockBufferAssureMemoryNowFlag,
            blockBufferOut: &block), noErr)
        let data = try XCTUnwrap(block)
        var pointer: UnsafeMutablePointer<Int8>?
        XCTAssertEqual(CMBlockBufferGetDataPointer(data, atOffset: 0, lengthAtOffsetOut: nil,
            totalLengthOut: nil, dataPointerOut: &pointer), noErr)
        try XCTUnwrap(pointer).withMemoryRebound(to: Float.self, capacity: frames.count * 2) { values in
            for frame in 0..<frames.count {
                let phase = 2 * Double.pi * frequency * Double(frames.lowerBound + frame) / 48_000
                let value = Float(sin(phase) * 0.12)
                values[frame * 2] = value
                values[frame * 2 + 1] = value
            }
        }
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48_000),
                                       presentationTimeStamp: time, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        XCTAssertEqual(CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: data,
            formatDescription: try XCTUnwrap(format), sampleCount: frames.count, sampleTimingEntryCount: 1,
            sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil,
            sampleBufferOut: &sample), noErr)
        return try XCTUnwrap(sample)
    }

    private func solidFrame(width: Int, height: Int, color: [UInt8]) throws -> CVPixelBuffer {
        var result: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA,
            [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary, &result), kCVReturnSuccess)
        let frame = try XCTUnwrap(result)
        XCTAssertEqual(CVPixelBufferLockBaseAddress(frame, []), kCVReturnSuccess)
        defer { CVPixelBufferUnlockBaseAddress(frame, []) }
        let pixels = try XCTUnwrap(CVPixelBufferGetBaseAddress(frame)).assumingMemoryBound(to: UInt8.self)
        let rowBytes = CVPixelBufferGetBytesPerRow(frame)
        for y in 0..<height {
            for x in 0..<width {
                for channel in 0..<4 { pixels[y * rowBytes + x * 4 + channel] = color[channel] }
            }
        }
        return frame
    }
}
