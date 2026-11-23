import AVFoundation
import CoreVideo
import XCTest
@testable import Webcam

@MainActor
final class MixerExportTests: XCTestCase {
    func testFirstAudioEnabledLaterRetainsLeadingSilentInterval() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("WebcamLateAudioTests-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let recorder = try MovieRecorder(width: 320, height: 180, camera: CameraService(), rect: .zero,
            shape: .circle, microphone: true, systemAudio: true, outputDirectory: directory)
        recorder.setAudioEnabled(microphone: false, systemAudio: false)
        recorder.acceptScreenFrame(try screenFrame())
        recorder.begin()
        let url: URL
        do {
            try await Task.sleep(for: .milliseconds(600))
            recorder.setAudioEnabled(microphone: true, systemAudio: false)
            let start = CMClockGetTime(CMClockGetHostTimeClock())
            for chunk in 0..<16 {
                let time = CMTimeAdd(start, CMTime(value: Int64(chunk * 960), timescale: 48_000))
                recorder.acceptAudioFrameForTesting(try tone(frequency: 500, chunk: chunk, at: time), microphone: true)
                try await Task.sleep(for: .milliseconds(20))
            }
            recorder.pause()
            url = try await recorder.finish().get()
        } catch {
            await recorder.cancel()
            throw error
        }
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(tracks.count, 1)
        let (samples, rate) = try decode(track: XCTUnwrap(tracks.first), asset: asset)
        let onset = try XCTUnwrap(samples.firstIndex { abs($0) > 0.01 })
        XCTAssertGreaterThan(Double(onset) / rate, 0.5, "Enabling later must preserve the leading silent video interval")
        XCTAssertLessThan(Double(onset) / rate, 0.75)
        XCTAssertGreaterThan(amplitude(samples[onset...], frequency: 500, rate: rate), 0.03)
        XCTAssertNil(recorder.warningMessage)
    }

    func testLiveAudioSwitchesMuteAndReenableEachSourceInSavedMP4() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("WebcamAudioSwitchTests-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let camera = CameraService()
        let recorder = try MovieRecorder(width: 320, height: 180, camera: camera, rect: .zero,
            shape: .circle, microphone: true, systemAudio: true, outputDirectory: directory)
        recorder.acceptScreenFrame(try screenFrame())
        recorder.begin()
        let url: URL
        do {
            try await Task.sleep(for: .milliseconds(80))
            let start = CMClockGetTime(CMClockGetHostTimeClock())
            for chunk in 0..<64 {
                if chunk == 16 { recorder.setAudioEnabled(microphone: false, systemAudio: true) }
                if chunk == 32 { recorder.setAudioEnabled(microphone: true, systemAudio: false) }
                if chunk == 48 { recorder.setAudioEnabled(microphone: true, systemAudio: true) }
                let time = CMTimeAdd(start, CMTime(value: Int64(chunk * 960), timescale: 48_000))
                // Disabled ScreenCaptureKit sources stop delivering buffers; resumed timestamps
                // must preserve the silent interval rather than collapsing the source timeline.
                if !(16..<32).contains(chunk) {
                    recorder.acceptAudioFrameForTesting(try tone(frequency: 500, chunk: chunk, at: time), microphone: true)
                }
                if !(32..<48).contains(chunk) {
                    recorder.acceptAudioFrameForTesting(try tone(frequency: 1_000, chunk: chunk, at: time), microphone: false)
                }
                try await Task.sleep(for: .milliseconds(20))
            }
            recorder.pause()
            url = try await recorder.finish().get()
        } catch {
            await recorder.cancel()
            throw error
        }
        XCTAssertNil(recorder.warningMessage)
        XCTAssertFalse(camera.isRunning)
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(tracks.count, 1)
        let (samples, rate) = try decode(track: XCTUnwrap(tracks.first), asset: asset)
        let onset = try XCTUnwrap(samples.firstIndex { abs($0) > 0.01 })
        var microphone: [Double] = [], system: [Double] = []
        for segment in 0..<4 {
            let lower = onset + Int((Double(segment) * 0.32 + 0.06) * rate)
            let upper = onset + Int((Double(segment) * 0.32 + 0.24) * rate)
            XCTAssertLessThanOrEqual(upper, samples.count)
            guard lower < samples.count, upper <= samples.count else {
                throw NSError(domain: "MixerExportTests.shortAudio", code: 1)
            }
            let window = samples[lower..<min(upper, samples.count)]
            microphone.append(amplitude(window, frequency: 500, rate: rate))
            system.append(amplitude(window, frequency: 1_000, rate: rate))
        }
        XCTAssertGreaterThan(microphone[0], 0.03)
        XCTAssertGreaterThan(system[0], 0.03)
        XCTAssertLessThan(microphone[1], max(0.004, microphone[0] * 0.12))
        XCTAssertGreaterThan(system[1], system[0] * 0.8, "Turning Microphone off must leave Mac Audio on")
        XCTAssertGreaterThan(microphone[2], microphone[0] * 0.8, "Microphone must be audible again after enabling")
        XCTAssertLessThan(system[2], max(0.004, system[0] * 0.12))
        XCTAssertGreaterThan(microphone[3], microphone[0] * 0.8)
        XCTAssertGreaterThan(system[3], system[0] * 0.8, "Mac Audio must be audible again after enabling")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [url.lastPathComponent])
    }

    func testLiveMicrophoneAndSystemGainsSurviveMixedAACExport() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("WebcamMixerTests-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let camera = CameraService()
        let recorder = try MovieRecorder(width: 320, height: 180, camera: camera, rect: .zero,
            shape: .rounded, microphone: true, systemAudio: true, microphoneGain: 1,
            systemGain: 0.25, outputDirectory: directory)
        recorder.acceptScreenFrame(try screenFrame())
        recorder.begin()
        let url: URL
        do {
            try await Task.sleep(for: .milliseconds(80))
            let start = CMClockGetTime(CMClockGetHostTimeClock())
            for chunk in 0..<32 {
                if chunk == 16 { recorder.updateAudioGains(microphone: 0, system: 1) }
                let time = CMTimeAdd(start, CMTime(value: Int64(chunk * 960), timescale: 48_000))
                recorder.acceptAudioFrameForTesting(try tone(frequency: 500, chunk: chunk, at: time), microphone: true)
                recorder.acceptAudioFrameForTesting(try tone(frequency: 1_000, chunk: chunk, at: time), microphone: false)
                try await Task.sleep(for: .milliseconds(20))
            }
            recorder.pause()
            url = try await recorder.finish().get()
        } catch {
            await recorder.cancel()
            throw error
        }
        XCTAssertNil(recorder.warningMessage, "Gain verification requires the successful one-track mix")
        XCTAssertFalse(camera.isRunning)
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(tracks.count, 1)
        let track = try XCTUnwrap(tracks.first)
        let descriptions = try await track.load(.formatDescriptions)
        XCTAssertEqual(CMFormatDescriptionGetMediaSubType(try XCTUnwrap(descriptions.first)), kAudioFormatMPEG4AAC)
        let (samples, rate) = try decode(track: track, asset: asset)
        let onset = try XCTUnwrap(samples.firstIndex { abs($0) > 0.01 }, "The mix must contain audible samples")
        func window(_ start: Double, _ end: Double) throws -> ArraySlice<Float> {
            let lower = onset + Int(start * rate), upper = onset + Int(end * rate)
            XCTAssertLessThanOrEqual(upper, samples.count)
            guard upper <= samples.count else { throw NSError(domain: "MixerExportTests.shortAudio", code: 1) }
            return samples[lower..<upper]
        }
        // Ignore AAC priming and the gain boundary; each window contains whole tone cycles.
        let early = try window(0.06, 0.24), late = try window(0.40, 0.58)
        let microphoneEarly = amplitude(early, frequency: 500, rate: rate)
        let microphoneLate = amplitude(late, frequency: 500, rate: rate)
        let systemEarly = amplitude(early, frequency: 1_000, rate: rate)
        let systemLate = amplitude(late, frequency: 1_000, rate: rate)
        XCTAssertGreaterThan(microphoneEarly, 0.03)
        XCTAssertGreaterThan(systemEarly, 0.005)
        XCTAssertGreaterThan(microphoneEarly, systemEarly * 2, "Initial system gain must attenuate only its source")
        XCTAssertLessThan(microphoneLate, max(0.004, microphoneEarly * 0.12), "Live microphone mute must persist in the MP4")
        XCTAssertGreaterThan(systemLate, systemEarly * 2, "Live system gain must increase independently")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [url.lastPathComponent])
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

    private func decode(track: AVAssetTrack, asset: AVAsset) throws -> ([Float], Double) {
        let reader = try AVAssetReader(asset: asset)
        defer { reader.cancelReading() }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMIsFloatKey: true,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsNonInterleaved: false
        ])
        reader.add(output)
        XCTAssertTrue(reader.startReading(), reader.error?.localizedDescription ?? "AAC reader failed")
        var decoded: [Float] = [], rate = 0.0
        while let sample = output.copyNextSampleBuffer() {
            let format = try XCTUnwrap(CMSampleBufferGetFormatDescription(sample))
            let stream = try XCTUnwrap(CMAudioFormatDescriptionGetStreamBasicDescription(format)).pointee
            rate = stream.mSampleRate
            let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            let timelineStart = max(0, Int((time * rate).rounded()))
            if timelineStart > decoded.count {
                decoded.append(contentsOf: repeatElement(0, count: timelineStart - decoded.count))
            }
            let channels = Int(stream.mChannelsPerFrame)
            XCTAssertEqual(channels, 2)
            let block = try XCTUnwrap(CMSampleBufferGetDataBuffer(sample))
            let length = CMBlockBufferGetDataLength(block)
            var values = [Float](repeating: 0, count: length / MemoryLayout<Float>.size)
            let status = values.withUnsafeMutableBytes {
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: $0.baseAddress!)
            }
            XCTAssertEqual(status, noErr)
            for index in stride(from: 0, to: values.count, by: max(1, channels)) { decoded.append(values[index]) }
        }
        XCTAssertEqual(reader.status, .completed, reader.error?.localizedDescription ?? "AAC decode failed")
        XCTAssertEqual(rate, 48_000)
        return (decoded, rate)
    }

    private func tone(frequency: Double, chunk: Int, at time: CMTime) throws -> CMSampleBuffer {
        let count = 960, channels = 2, bytesPerFrame: UInt32 = 8
        var stream = AudioStreamBasicDescription(mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: bytesPerFrame, mFramesPerPacket: 1, mBytesPerFrame: bytesPerFrame,
            mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
        var format: CMAudioFormatDescription?
        XCTAssertEqual(CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &stream,
            layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil,
            extensions: nil, formatDescriptionOut: &format), noErr)
        var block: CMBlockBuffer?
        let length = count * channels * MemoryLayout<Float>.size
        XCTAssertEqual(CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil,
            blockLength: length, blockAllocator: kCFAllocatorDefault, customBlockSource: nil,
            offsetToData: 0, dataLength: length, flags: kCMBlockBufferAssureMemoryNowFlag,
            blockBufferOut: &block), noErr)
        let data = try XCTUnwrap(block)
        var pointer: UnsafeMutablePointer<Int8>?
        XCTAssertEqual(CMBlockBufferGetDataPointer(data, atOffset: 0, lengthAtOffsetOut: nil,
            totalLengthOut: nil, dataPointerOut: &pointer), noErr)
        try XCTUnwrap(pointer).withMemoryRebound(to: Float.self, capacity: count * channels) { values in
            for frame in 0..<count {
                let phase = 2 * Double.pi * frequency * Double(chunk * count + frame) / 48_000
                let value = Float(sin(phase) * 0.12)
                values[frame * channels] = value
                values[frame * channels + 1] = value
            }
        }
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48_000),
                                       presentationTimeStamp: time, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        XCTAssertEqual(CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: data,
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
}
