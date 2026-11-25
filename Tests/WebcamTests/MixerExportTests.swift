import AVFoundation
import CoreVideo
import XCTest
@testable import Horus

@MainActor
final class MixerExportTests: XCTestCase {
    func testFirstAudioEnabledLaterRetainsLeadingSilentInterval() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("HorusLateAudioTests-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let recorder = try MovieRecorder(width: 320, height: 180, camera: CameraService(), rect: .zero,
            shape: .circle, microphone: true, systemAudio: true, outputDirectory: directory)
        recorder.setAudioEnabled(microphone: false, systemAudio: false)
        recorder.acceptScreenFrame(try screenFrame())
        let requestedAt = CMClockGetTime(CMClockGetHostTimeClock())
        recorder.begin()
        let url: URL
        let capture: ToneCapture
        do {
            try await Task.sleep(for: .milliseconds(600))
            capture = try await captureTones(recorder, phases: [AudioPhase(system: false)])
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
        let actualWait = CMTimeSubtract(capture.anchor, requestedAt).seconds
        XCTAssertLessThan(Double(onset) / rate, actualWait + 0.15)
        XCTAssertGreaterThan(amplitude(samples[onset...], frequency: 500, rate: rate), 0.03)
        XCTAssertNil(recorder.warningMessage)
    }

    func testLiveAudioSwitchesMuteAndReenableEachSourceInSavedMP4() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("HorusAudioSwitchTests-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let camera = CameraService()
        let recorder = try MovieRecorder(width: 320, height: 180, camera: camera, rect: .zero,
            shape: .circle, microphone: true, systemAudio: true, outputDirectory: directory)
        recorder.acceptScreenFrame(try screenFrame())
        recorder.begin()
        let url: URL
        let capture: ToneCapture
        do {
            try await Task.sleep(for: .milliseconds(80))
            capture = try await captureTones(recorder, phases: [
                AudioPhase(), AudioPhase(microphone: false), AudioPhase(system: false), AudioPhase()
            ])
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
        for segment in capture.segments.indices {
            let window = try measuredWindow(samples, onset: onset, capture: capture, segment: segment, rate: rate)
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

    func testQueuedAudioCallbacksStayMutedAndBothSourcesReenableInSavedMP4() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("HorusQueuedAudioTests-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let recorder = try MovieRecorder(width: 320, height: 180, camera: CameraService(), rect: .zero,
            shape: .circle, microphone: true, systemAudio: true, outputDirectory: directory)
        recorder.acceptScreenFrame(try screenFrame())
        recorder.begin()
        let url: URL
        let capture: ToneCapture
        do {
            try await Task.sleep(for: .milliseconds(80))
            capture = try await captureTones(recorder, phases: [
                AudioPhase(), AudioPhase(microphone: false), AudioPhase(microphone: false, system: false),
                AudioPhase(system: false), AudioPhase()
            ], feedWhileDisabled: true, queueBeforeDisabling: true)
            recorder.pause()
            url = try await recorder.finish().get()
        } catch {
            await recorder.cancel()
            throw error
        }
        XCTAssertNil(recorder.warningMessage)
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(tracks.count, 1)
        let (samples, rate) = try decode(track: XCTUnwrap(tracks.first), asset: asset)
        let onset = try XCTUnwrap(samples.firstIndex { abs($0) > 0.01 })
        let windows = try capture.segments.indices.map {
            try measuredWindow(samples, onset: onset, capture: capture, segment: $0, rate: rate)
        }
        let microphone = windows.map { amplitude($0, frequency: 500, rate: rate) }
        let system = windows.map { amplitude($0, frequency: 1_000, rate: rate) }
        XCTAssertGreaterThan(microphone[0], 0.03)
        XCTAssertGreaterThan(system[0], 0.03)
        for segment in [1, 2] {
            XCTAssertLessThan(microphone[segment], max(0.004, microphone[0] * 0.12),
                              "Microphone callbacks queued before Off must remain muted")
        }
        XCTAssertGreaterThan(system[1], system[0] * 0.8, "Microphone Off must leave Mac Audio audible")
        for segment in [2, 3] {
            XCTAssertLessThan(system[segment], max(0.004, system[0] * 0.12),
                              "Mac Audio callbacks queued before Off must remain muted")
        }
        let mutedRMS = sqrt(windows[2].reduce(0.0) { $0 + Double($1) * Double($1) } / Double(windows[2].count))
        XCTAssertLessThan(mutedRMS, 0.004, "Both Off must produce silence even while both routes deliver PCM")
        XCTAssertGreaterThan(microphone[3], microphone[0] * 0.8, "Microphone must reenable independently")
        XCTAssertGreaterThan(microphone[4], microphone[0] * 0.8)
        XCTAssertGreaterThan(system[4], system[0] * 0.8, "Both sources must return after both were muted")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [url.lastPathComponent])
    }

    func testLiveMicrophoneAndSystemGainsSurviveMixedAACExport() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("HorusMixerTests-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let camera = CameraService()
        let recorder = try MovieRecorder(width: 320, height: 180, camera: camera, rect: .zero,
            shape: .rounded, microphone: true, systemAudio: true, microphoneGain: 1,
            systemGain: 0.25, outputDirectory: directory)
        recorder.acceptScreenFrame(try screenFrame())
        recorder.begin()
        let url: URL
        let capture: ToneCapture
        do {
            try await Task.sleep(for: .milliseconds(80))
            capture = try await captureTones(recorder, phases: [
                AudioPhase(systemGain: 0.25), AudioPhase(microphoneGain: 0)
            ])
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
        let early = try measuredWindow(samples, onset: onset, capture: capture, segment: 0, rate: rate)
        let late = try measuredWindow(samples, onset: onset, capture: capture, segment: 1, rate: rate)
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

    private struct AudioPhase {
        var microphone = true
        var system = true
        var microphoneGain = 1.0
        var systemGain = 1.0
    }

    private struct ToneCapture {
        let anchor: CMTime
        let segments: [Range<Int>]
    }

    private func captureTones(_ recorder: MovieRecorder, phases: [AudioPhase],
                              feedWhileDisabled: Bool = false,
                              queueBeforeDisabling: Bool = false) async throws -> ToneCapture {
        let anchor = CMClockGetTime(CMClockGetHostTimeClock())
        let rate = 48_000.0
        var segments: [Range<Int>] = []
        var frameCursor = 0
        func hostFrame() -> Int {
            Int((CMTimeSubtract(CMClockGetTime(CMClockGetHostTimeClock()), anchor).seconds * rate).rounded())
        }
        var previous = AudioPhase()
        for phase in phases {
            // Drain the preceding phase before its gate changes, then observe when the new phase
            // actually begins. This tests saved transitions rather than scheduler latency.
            await drain(recorder)
            let disablesSource = (previous.microphone && !phase.microphone) || (previous.system && !phase.system)
            var queuedStart: Int?
            if queueBeforeDisabling && disablesSource {
                let start = max(frameCursor, hostFrame())
                queuedStart = start
                // A delayed callback can contain a backlog captured before Off was requested.
                // Queue it before changing the gate and keep it long enough to reach the measured
                // window, so an asynchronous gate change cannot leak PCM unnoticed at its edge.
                try await Task.sleep(for: .milliseconds(200))
                let end = max(start + 1, hostFrame())
                let frames = start..<end
                let time = CMTimeAdd(anchor, CMTime(value: Int64(start), timescale: 48_000))
                let microphone = try tone(frequency: 500, frames: frames, at: time)
                let system = try tone(frequency: 1_000, frames: frames, at: time)
                let release = DispatchSemaphore(value: 0)
                await withCheckedContinuation { continuation in
                    recorder.queue.async {
                        continuation.resume()
                        release.wait()
                    }
                }
                recorder.acceptAudioFrameForTesting(microphone, microphone: true)
                recorder.acceptAudioFrameForTesting(system, microphone: false)
                recorder.setAudioEnabled(microphone: phase.microphone, systemAudio: phase.system)
                release.signal()
                frameCursor = end
            } else {
                recorder.setAudioEnabled(microphone: phase.microphone, systemAudio: phase.system)
            }
            recorder.updateAudioGains(microphone: phase.microphoneGain, system: phase.systemGain)
            await drain(recorder)
            let start = queuedStart ?? max(frameCursor, hostFrame())
            frameCursor = max(frameCursor, start)
            for packet in 0..<16 {
                // Exercise delayed delivery deliberately. Each packet covers all elapsed capture
                // frames, as a real audio device does, instead of pretending every sleep was 20 ms.
                try await Task.sleep(for: .milliseconds(packet.isMultiple(of: 4) ? 40 : 20))
                let end = max(frameCursor + 1, hostFrame())
                let frames = frameCursor..<end
                let time = CMTimeAdd(anchor, CMTime(value: Int64(frameCursor), timescale: 48_000))
                if phase.microphone || feedWhileDisabled {
                    recorder.acceptAudioFrameForTesting(try tone(frequency: 500, frames: frames, at: time), microphone: true)
                }
                if phase.system || feedWhileDisabled {
                    recorder.acceptAudioFrameForTesting(try tone(frequency: 1_000, frames: frames, at: time), microphone: false)
                }
                frameCursor = end
            }
            segments.append(start..<frameCursor)
            previous = phase
        }
        await drain(recorder)
        return ToneCapture(anchor: anchor, segments: segments)
    }

    private func drain(_ recorder: MovieRecorder) async {
        await withCheckedContinuation { continuation in
            recorder.queue.async { continuation.resume() }
        }
    }

    private func measuredWindow(_ samples: [Float], onset: Int, capture: ToneCapture,
                                segment: Int, rate: Double) throws -> ArraySlice<Float> {
        let frames = capture.segments[segment]
        let origin = capture.segments[0].lowerBound
        let margin = Int(0.06 * rate)
        let lower = onset + frames.lowerBound - origin + margin
        let upper = onset + frames.upperBound - origin - margin
        XCTAssertGreaterThan(upper - lower, Int(0.1 * rate), "A stable phase must have enough decoded audio to measure")
        XCTAssertLessThanOrEqual(upper, samples.count)
        guard lower >= 0, upper > lower, upper <= samples.count else {
            throw NSError(domain: "MixerExportTests.shortAudio", code: 1)
        }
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

    private func tone(frequency: Double, frames: Range<Int>, at time: CMTime) throws -> CMSampleBuffer {
        let count = frames.count, channels = 2, bytesPerFrame: UInt32 = 8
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
                let phase = 2 * Double.pi * frequency * Double(frames.lowerBound + frame) / 48_000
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
