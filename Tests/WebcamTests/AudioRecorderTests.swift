import AVFoundation
import CoreVideo
import XCTest
@testable import Webcam

/// Synthetic PCM and pixels exercise the real encoders without opening microphone or camera hardware.
@MainActor
final class AudioRecorderTests: XCTestCase {
    func testSystemAudioOnlyProducesAACWithoutOpeningCamera() async throws {
        try await verifySingleAudioTrack(microphone: false, systemAudio: true)
    }

    func testMonoMicrophoneResamplesToStereoAAC() async throws {
        try await verifySingleAudioTrack(microphone: true, systemAudio: false)
    }

    func testMicrophoneAndSystemAudioExportOneMixedAACTrack() async throws {
        try await verifySingleAudioTrack(microphone: true, systemAudio: true)
    }

    func testAudioExportFailurePreservesPlayableVideoAndSeparateAudioWithWarning() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let camera = CameraService()
        let (url, warning) = try await record(camera: camera, in: directory,
                                             microphone: true, systemAudio: true, failExport: true)
        XCTAssertFalse(camera.isRunning)
        XCTAssertFalse(url.lastPathComponent.hasPrefix("."))
        XCTAssertFalse(try XCTUnwrap(warning).isEmpty)
        let asset = AVURLAsset(url: url)
        let video = try await asset.loadTracks(withMediaType: .video)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        let duration = try await asset.load(.duration)
        XCTAssertEqual(video.count, 1)
        XCTAssertEqual(audio.count, 2, "Recovery must retain both original audio sources")
        XCTAssertGreaterThan(duration.seconds, 0.2)
        for track in audio { try await assertReadableAAC(track, asset: asset) }
        let reader = try AVAssetReader(asset: asset)
        defer { reader.cancelReading() }
        let output = AVAssetReaderTrackOutput(track: try XCTUnwrap(video.first), outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        reader.add(output)
        XCTAssertTrue(reader.startReading())
        XCTAssertNotNil(output.copyNextSampleBuffer(), "Recovered video must still decode")
        XCTAssertEqual(try contents(directory).map(\.lastPathComponent), [url.lastPathComponent])
    }

    private func verifySingleAudioTrack(microphone: Bool, systemAudio: Bool) async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let camera = CameraService()
        let (url, warning) = try await record(camera: camera, in: directory,
                                             microphone: microphone, systemAudio: systemAudio)
        XCTAssertNil(warning)
        XCTAssertFalse(camera.isRunning)
        XCTAssertFalse(camera.isStarting)
        let asset = AVURLAsset(url: url)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        let video = try await asset.loadTracks(withMediaType: .video)
        XCTAssertEqual(audio.count, 1, "The exported movie must play both enabled sources together")
        XCTAssertEqual(video.count, 1)
        try await assertReadableAAC(try XCTUnwrap(audio.first), asset: asset)
        XCTAssertEqual(try contents(directory).map(\.lastPathComponent), [url.lastPathComponent])
    }

    private func assertReadableAAC(_ track: AVAssetTrack, asset: AVAsset) async throws {
        let descriptions = try await track.load(.formatDescriptions)
        let description = try XCTUnwrap(descriptions.first)
        XCTAssertEqual(CMFormatDescriptionGetMediaSubType(description), kAudioFormatMPEG4AAC)
        let stream = try XCTUnwrap(CMAudioFormatDescriptionGetStreamBasicDescription(description)).pointee
        XCTAssertEqual(stream.mSampleRate, 48_000)
        XCTAssertEqual(stream.mChannelsPerFrame, 2)

        let reader = try AVAssetReader(asset: asset)
        defer { reader.cancelReading() }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsNonInterleaved: false
        ])
        reader.add(output)
        XCTAssertTrue(reader.startReading(), reader.error?.localizedDescription ?? "Audio decoder failed")
        var peak: Float = 0
        while let sample = output.copyNextSampleBuffer(), let block = CMSampleBufferGetDataBuffer(sample) {
            let length = CMBlockBufferGetDataLength(block)
            var samples = [Float](repeating: 0, count: length / MemoryLayout<Float>.size)
            let status = samples.withUnsafeMutableBytes { bytes in
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: bytes.baseAddress!)
            }
            XCTAssertEqual(status, noErr)
            for value in samples { peak = max(peak, abs(value)) }
        }
        XCTAssertEqual(reader.status, .completed, reader.error?.localizedDescription ?? "Audio read failed")
        XCTAssertGreaterThan(peak, 0.01, "Encoded audio must contain the supplied tone")
    }

    private func record(camera: CameraService, in directory: URL, microphone: Bool,
                        systemAudio: Bool, failExport: Bool = false) async throws -> (URL, String?) {
        let recorder = try MovieRecorder(width: 320, height: 180, camera: camera, rect: .zero,
                                        shape: .rounded, microphone: microphone, systemAudio: systemAudio,
                                        outputDirectory: directory)
        if failExport { recorder.audioExportFailureForTesting = NSError(domain: "AudioRecorderTests", code: 42) }
        recorder.acceptScreenFrame(try screenFrame())
        recorder.begin()
        do {
            // Wait for the writer's first video frame before supplying host-clock audio timestamps.
            try await Task.sleep(for: .milliseconds(80))
            for _ in 0..<12 {
                let timestamp = CMClockGetTime(CMClockGetHostTimeClock())
                if microphone {
                    // ScreenCaptureKit exposes the microphone's native rate and channel count.
                    recorder.acceptAudioFrameForTesting(try audioFrame(at: timestamp, rate: 44_100,
                                                                       channels: 1, frequency: 500), microphone: true)
                }
                if systemAudio {
                    recorder.acceptAudioFrameForTesting(try audioFrame(at: timestamp, rate: 48_000,
                                                                       channels: 2, frequency: 1_000), microphone: false)
                }
                try await Task.sleep(for: .milliseconds(20))
            }
            recorder.pause()
            let url = try await recorder.finish().get()
            return (url, recorder.warningMessage)
        } catch {
            await recorder.cancel()
            throw error
        }
    }

    private func audioFrame(at timestamp: CMTime, rate: Double, channels: UInt32,
                            frequency: Float) throws -> CMSampleBuffer {
        let count = Int(rate / 50) // 20 ms of interleaved 32-bit floating-point PCM.
        let bytesPerFrame = channels * 4
        var stream = AudioStreamBasicDescription(mSampleRate: rate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: bytesPerFrame, mFramesPerPacket: 1, mBytesPerFrame: bytesPerFrame,
            mChannelsPerFrame: channels, mBitsPerChannel: 32, mReserved: 0)
        var format: CMAudioFormatDescription?
        XCTAssertEqual(CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &stream,
            layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil,
            extensions: nil, formatDescriptionOut: &format), noErr)
        var block: CMBlockBuffer?
        let byteCount = count * Int(bytesPerFrame)
        XCTAssertEqual(CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault,
            memoryBlock: nil, blockLength: byteCount, blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil, offsetToData: 0, dataLength: byteCount,
            flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block), noErr)
        let dataBlock = try XCTUnwrap(block)
        var pointer: UnsafeMutablePointer<Int8>?
        XCTAssertEqual(CMBlockBufferGetDataPointer(dataBlock, atOffset: 0, lengthAtOffsetOut: nil,
                                                  totalLengthOut: nil, dataPointerOut: &pointer), noErr)
        try XCTUnwrap(pointer).withMemoryRebound(to: Float.self, capacity: count * Int(channels)) { values in
            for frame in 0..<count {
                let value = sin(Float(frame) / Float(rate) * frequency * 2 * .pi) * 0.1
                for channel in 0..<Int(channels) { values[frame * Int(channels) + channel] = value }
            }
        }
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: CMTimeScale(rate)),
                                       presentationTimeStamp: timestamp, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        XCTAssertEqual(CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: dataBlock,
            formatDescription: try XCTUnwrap(format), sampleCount: count, sampleTimingEntryCount: 1,
            sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil,
            sampleBufferOut: &sample), noErr)
        return try XCTUnwrap(sample)
    }

    private func screenFrame() throws -> CVPixelBuffer {
        var result: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, 320, 180, kCVPixelFormatType_32BGRA,
            [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary, &result), kCVReturnSuccess)
        let frame = try XCTUnwrap(result)
        CVPixelBufferLockBaseAddress(frame, [])
        defer { CVPixelBufferUnlockBaseAddress(frame, []) }
        memset(try XCTUnwrap(CVPixelBufferGetBaseAddress(frame)), 64,
               CVPixelBufferGetBytesPerRow(frame) * CVPixelBufferGetHeight(frame))
        return frame
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("WebcamAudioTests-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func contents(_ directory: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    }
}
