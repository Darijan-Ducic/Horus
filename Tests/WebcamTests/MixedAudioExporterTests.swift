import AVFoundation
import CoreVideo
import XCTest
@testable import Horus

@MainActor
final class MixedAudioExporterTests: XCTestCase {
    func testMixPreservesCompressedHighFrameRateVideoAndAudioTimeline() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("source.mp4")
        let destination = directory.appendingPathComponent("mixed.mp4")
        try await makeSource(at: source)
        let sourceBytes = try Data(contentsOf: source)
        let original = AVURLAsset(url: source)
        let originalVideoTracks = try await original.loadTracks(withMediaType: .video)
        let originalVideo = try XCTUnwrap(originalVideoTracks.first)
        let originalFrames = try compressedFrames(in: original, track: originalVideo)
        XCTAssertEqual(originalFrames.count, 100, "The original fixture must contain every encoded video frame")
        let originalDuration = try await original.load(.duration)
        let originalAudioTracks = try await original.loadTracks(withMediaType: .audio)
        for track in originalAudioTracks {
            let range = try await track.load(.timeRange)
            XCTAssertLessThan(CMTimeRangeGetEnd(range).seconds, originalDuration.seconds - 0.2,
                              "The fixture must include a video tail after both audio routes finish")
        }
        XCTAssertGreaterThan(Double(originalFrames.count) / originalDuration.seconds, 45)
        let intervals = zip(originalFrames, originalFrames.dropFirst()).map { first, second in
            CMTimeSubtract(second.time, first.time).seconds
        }
        XCTAssertGreaterThan(try XCTUnwrap(intervals.max()), try XCTUnwrap(intervals.min()) * 1.5,
                             "The fixture must include missed capture deadlines, not a uniform timeline")

        try await MixedAudioExporter.export(source: source, to: destination)

        let result = AVURLAsset(url: destination)
        let videoTracks = try await result.loadTracks(withMediaType: .video)
        let video = try XCTUnwrap(videoTracks.first)
        XCTAssertEqual(videoTracks.count, 1)
        let frames = try compressedFrames(in: result, track: video)
        XCTAssertEqual(frames.map(\.payload), originalFrames.map(\.payload),
                       "Audio mixing must copy every compressed H.264 frame without re-encoding")
        XCTAssertEqual(frames.map(\.time), originalFrames.map(\.time),
                       "Audio mixing must preserve every irregular presentation timestamp")
        XCTAssertEqual(frames.map(\.duration), originalFrames.map(\.duration))
        let size = try await video.load(.naturalSize)
        let originalSize = try await originalVideo.load(.naturalSize)
        let transform = try await video.load(.preferredTransform)
        let originalTransform = try await originalVideo.load(.preferredTransform)
        let duration = try await result.load(.duration)
        XCTAssertEqual(size, CGSize(width: 640, height: 360))
        XCTAssertEqual(size, originalSize)
        XCTAssertEqual(transform, originalTransform)
        XCTAssertEqual(duration.seconds, originalDuration.seconds, accuracy: 1.0 / 60_000)

        let audioTracks = try await result.loadTracks(withMediaType: .audio)
        XCTAssertEqual(audioTracks.count, 1)
        let audio = try XCTUnwrap(audioTracks.first)
        let descriptions = try await audio.load(.formatDescriptions)
        XCTAssertEqual(CMFormatDescriptionGetMediaSubType(try XCTUnwrap(descriptions.first)), kAudioFormatMPEG4AAC)
        let (samples, rate) = try decodedAudio(in: result, track: audio)
        let leading = try window(samples, rate: rate, seconds: 0.03..<0.15)
        let microphoneOnly = try window(samples, rate: rate, seconds: 0.25..<0.35)
        let both = try window(samples, rate: rate, seconds: 0.65..<1.25)
        XCTAssertLessThan(amplitude(leading, frequency: 500, rate: rate), 0.003)
        XCTAssertGreaterThan(amplitude(microphoneOnly, frequency: 500, rate: rate), 0.07)
        XCTAssertLessThan(amplitude(microphoneOnly, frequency: 1_000, rate: rate), 0.005,
                          "The later audio route must retain its original start time")
        XCTAssertGreaterThan(amplitude(both, frequency: 500, rate: rate), 0.07)
        XCTAssertGreaterThan(amplitude(both, frequency: 1_000, rate: rate), 0.07)
        XCTAssertEqual(try Data(contentsOf: source), sourceBytes, "The caller retains the original until success")
        XCTAssertEqual(try directoryContents(directory), Set(["source.mp4", "mixed.mp4"]),
                       "Successful mixing must remove its audio intermediate and export sidecars")
    }

    func testDestinationCollisionPreservesBothOriginalFilesAndRemovesIntermediates() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("source.mp4")
        let destination = directory.appendingPathComponent("existing.mp4")
        try await makeSource(at: source)
        let sourceBytes = try Data(contentsOf: source)
        let existingBytes = Data("unrelated existing recording".utf8)
        try existingBytes.write(to: destination)
        do {
            try await MixedAudioExporter.export(source: source, to: destination)
            XCTFail("Mixing must not replace an existing recording")
        } catch {
            XCTAssertEqual(try Data(contentsOf: source), sourceBytes)
            XCTAssertEqual(try Data(contentsOf: destination), existingBytes)
            XCTAssertEqual(try directoryContents(directory), Set(["source.mp4", "existing.mp4"]),
                           "Failure after export must remove all owned intermediates")
        }
    }

    private struct CompressedFrame {
        let time: CMTime
        let duration: CMTime
        let payload: Data
    }

    private func compressedFrames(in asset: AVAsset, track: AVAssetTrack) throws -> [CompressedFrame] {
        let reader = try AVAssetReader(asset: asset)
        defer { reader.cancelReading() }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        reader.add(output)
        XCTAssertTrue(reader.startReading(), reader.error?.localizedDescription ?? "Compressed reader failed")
        var frames: [CompressedFrame] = []
        while let sample = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(sample) else {
                let count = CMSampleBufferGetNumSamples(sample)
                let size = CMSampleBufferGetTotalSampleSize(sample)
                let empty = (CMGetAttachment(sample, key: kCMSampleBufferAttachmentKey_EmptyMedia,
                                             attachmentModeOut: nil) as? Bool) == true
                // AVAssetReader can announce an empty edit or the end of media with a
                // valid, ready marker. Such a marker carries timing but no encoded frame.
                if CMSampleBufferIsValid(sample), CMSampleBufferDataIsReady(sample), size == 0,
                   count == 0 || empty {
                    continue
                }
                let filename = (asset as? AVURLAsset)?.url.lastPathComponent ?? "unknown asset"
                XCTFail("A compressed video sample has no payload: \(filename), samples=\(count), bytes=\(size)")
                throw FixtureError.missingCompressedData
            }
            var data = Data(count: CMBlockBufferGetDataLength(block))
            let status = data.withUnsafeMutableBytes {
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!)
            }
            XCTAssertEqual(status, noErr)
            frames.append(CompressedFrame(time: CMSampleBufferGetPresentationTimeStamp(sample),
                duration: CMSampleBufferGetDuration(sample), payload: data))
        }
        XCTAssertEqual(reader.status, .completed, reader.error?.localizedDescription ?? "Compressed read failed")
        return frames
    }

    private func makeSource(at url: URL) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 640, AVVideoHeightKey: 360,
            AVVideoCompressionPropertiesKey: [AVVideoExpectedSourceFrameRateKey: 60,
                AVVideoAverageBitRateKey: 2_000_000, AVVideoAllowFrameReorderingKey: false]
        ])
        video.transform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 360, ty: 0)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video,
            sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: 640, kCVPixelBufferHeightKey as String: 360])
        let microphone = audioInput(), system = audioInput()
        for input in [video, microphone, system] {
            XCTAssertTrue(writer.canAdd(input))
            writer.add(input)
        }
        XCTAssertTrue(writer.startWriting(), writer.error?.localizedDescription ?? "Fixture writer failed")
        writer.startSession(atSourceTime: .zero)
        defer { if writer.status == .writing { writer.cancelWriting() } }

        // A nominal 60 fps source with a skipped capture deadline every sixth frame.
        let times = (0..<100).map { CMTime(value: Int64($0 + $0 / 6) * 1_000, timescale: 60_000) }
        let end = CMTimeAdd(try XCTUnwrap(times.last), CMTime(value: 1_000, timescale: 60_000))
        let totalAudioFrames = Int(((end.seconds - 0.3) * 48_000).rounded())
        var videoIndex = 0, microphoneFrame = 9_600, systemFrame = 19_200
        var deadline = ContinuousClock.now + .seconds(20)

        // Offline inputs backpressure one another. Feed every ready input without waiting
        // for the chronologically earliest route, and mark each finished immediately so it
        // cannot hold the remaining inputs open while AVAssetWriter drains its buffers.
        while videoIndex < times.count || microphoneFrame < totalAudioFrames || systemFrame < totalAudioFrames {
            var progressed = false
            if videoIndex < times.count && video.isReadyForMoreMediaData {
                try appendVideo(videoIndex, at: times[videoIndex], to: adaptor, writer: writer)
                videoIndex += 1
                if videoIndex == times.count { video.markAsFinished() }
                progressed = true
            }
            if microphoneFrame < totalAudioFrames && microphone.isReadyForMoreMediaData {
                try appendAudio(from: &microphoneFrame, until: totalAudioFrames,
                                frequency: 500, to: microphone, writer: writer)
                if microphoneFrame == totalAudioFrames { microphone.markAsFinished() }
                progressed = true
            }
            if systemFrame < totalAudioFrames && system.isReadyForMoreMediaData {
                try appendAudio(from: &systemFrame, until: totalAudioFrames,
                                frequency: 1_000, to: system, writer: writer)
                if systemFrame == totalAudioFrames { system.markAsFinished() }
                progressed = true
            }
            if progressed {
                deadline = ContinuousClock.now + .seconds(20)
            } else {
                if writer.status != .writing { throw writer.error ?? FixtureError.writerStopped }
                if ContinuousClock.now > deadline {
                    throw FixtureError.writerTimedOut("video \(videoIndex)/\(times.count), microphone \(microphoneFrame)/\(totalAudioFrames), system \(systemFrame)/\(totalAudioFrames)")
                }
                try await Task.sleep(for: .milliseconds(2))
            }
        }
        writer.endSession(atSourceTime: end)
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed, writer.error?.localizedDescription ?? "Fixture write failed")
    }

    private func appendVideo(_ index: Int, at time: CMTime,
                             to adaptor: AVAssetWriterInputPixelBufferAdaptor, writer: AVAssetWriter) throws {
        var result: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, 640, 360, kCVPixelFormatType_32BGRA,
            [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary, &result), kCVReturnSuccess)
        let frame = try XCTUnwrap(result)
        CVPixelBufferLockBaseAddress(frame, [])
        memset(try XCTUnwrap(CVPixelBufferGetBaseAddress(frame)), Int32((index * 7) % 255),
               CVPixelBufferGetBytesPerRow(frame) * CVPixelBufferGetHeight(frame))
        CVPixelBufferUnlockBaseAddress(frame, [])
        XCTAssertTrue(adaptor.append(frame, withPresentationTime: time), writer.error?.localizedDescription ?? "Frame failed")
    }

    private func appendAudio(from cursor: inout Int, until end: Int, frequency: Double,
                             to input: AVAssetWriterInput, writer: AVAssetWriter) throws {
        let count = min(1_024, end - cursor)
        let sample = try tone(frequency: frequency, frames: cursor..<(cursor + count))
        XCTAssertTrue(input.append(sample), writer.error?.localizedDescription ?? "Audio fixture append failed")
        cursor += count
    }

    private func audioInput() -> AVAssetWriterInput {
        AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192_000])
    }

    private func tone(frequency: Double, frames: Range<Int>) throws -> CMSampleBuffer {
        var stream = AudioStreamBasicDescription(mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, mBytesPerPacket: 8,
            mFramesPerPacket: 1, mBytesPerFrame: 8, mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
        var format: CMAudioFormatDescription?
        XCTAssertEqual(CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &stream,
            layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil,
            formatDescriptionOut: &format), noErr)
        var block: CMBlockBuffer?
        let length = frames.count * 2 * MemoryLayout<Float>.size
        XCTAssertEqual(CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil,
            blockLength: length, blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0,
            dataLength: length, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block), noErr)
        let data = try XCTUnwrap(block)
        var pointer: UnsafeMutablePointer<Int8>?
        XCTAssertEqual(CMBlockBufferGetDataPointer(data, atOffset: 0, lengthAtOffsetOut: nil,
            totalLengthOut: nil, dataPointerOut: &pointer), noErr)
        try XCTUnwrap(pointer).withMemoryRebound(to: Float.self, capacity: frames.count * 2) { values in
            for (index, frame) in frames.enumerated() {
                let value = Float(sin(2 * Double.pi * frequency * Double(frame) / 48_000) * 0.12)
                values[index * 2] = value
                values[index * 2 + 1] = value
            }
        }
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48_000),
            presentationTimeStamp: CMTime(value: Int64(frames.lowerBound), timescale: 48_000), decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        XCTAssertEqual(CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: data,
            formatDescription: try XCTUnwrap(format), sampleCount: frames.count, sampleTimingEntryCount: 1,
            sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &sample), noErr)
        return try XCTUnwrap(sample)
    }

    private func decodedAudio(in asset: AVAsset, track: AVAssetTrack) throws -> ([Float], Double) {
        let reader = try AVAssetReader(asset: asset)
        defer { reader.cancelReading() }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMIsFloatKey: true, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsNonInterleaved: false])
        reader.add(output)
        XCTAssertTrue(reader.startReading(), reader.error?.localizedDescription ?? "Audio reader failed")
        var samples: [Float] = [], rate = 0.0
        while let sample = output.copyNextSampleBuffer() {
            let format = try XCTUnwrap(CMSampleBufferGetFormatDescription(sample))
            let stream = try XCTUnwrap(CMAudioFormatDescriptionGetStreamBasicDescription(format)).pointee
            rate = stream.mSampleRate
            let timelineStart = max(0, Int((CMSampleBufferGetPresentationTimeStamp(sample).seconds * rate).rounded()))
            if timelineStart > samples.count { samples.append(contentsOf: repeatElement(0, count: timelineStart - samples.count)) }
            let block = try XCTUnwrap(CMSampleBufferGetDataBuffer(sample))
            let length = CMBlockBufferGetDataLength(block)
            var values = [Float](repeating: 0, count: length / MemoryLayout<Float>.size)
            let status = values.withUnsafeMutableBytes {
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: $0.baseAddress!)
            }
            XCTAssertEqual(status, noErr)
            for index in stride(from: 0, to: values.count, by: Int(stream.mChannelsPerFrame)) { samples.append(values[index]) }
        }
        XCTAssertEqual(reader.status, .completed, reader.error?.localizedDescription ?? "Audio decode failed")
        XCTAssertEqual(rate, 48_000)
        return (samples, rate)
    }

    private func window(_ samples: [Float], rate: Double, seconds: Range<Double>) throws -> ArraySlice<Float> {
        let lower = Int((seconds.lowerBound * rate).rounded()), upper = Int((seconds.upperBound * rate).rounded())
        XCTAssertLessThanOrEqual(upper, samples.count)
        guard lower >= 0, upper <= samples.count else { throw FixtureError.missingSamples }
        return samples[lower..<upper]
    }

    private func amplitude(_ samples: ArraySlice<Float>, frequency: Double, rate: Double) -> Double {
        var sine = 0.0, cosine = 0.0
        for (index, sample) in samples.enumerated() {
            let phase = 2 * Double.pi * frequency * Double(index) / rate
            sine += Double(sample) * sin(phase)
            cosine += Double(sample) * cos(phase)
        }
        return 2 * hypot(sine, cosine) / Double(samples.count)
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("HorusMixTests-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func directoryContents(_ directory: URL) throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: directory.path))
    }

    private enum FixtureError: Error {
        case writerStopped, writerTimedOut(String), missingSamples, missingCompressedData
    }
}
