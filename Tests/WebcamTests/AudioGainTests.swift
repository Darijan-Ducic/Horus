import AVFoundation
import XCTest
@testable import Webcam

final class AudioGainTests: XCTestCase {
    func testClampsOutOfRangeAndNonFiniteGains() {
        XCTAssertEqual(AudioGain.clamped(-1), 0)
        XCTAssertEqual(AudioGain.clamped(3), 2)
        XCTAssertEqual(AudioGain.clamped(0.25), 0.25)
        for value in [Double.nan, .infinity, -.infinity] {
            XCTAssertEqual(AudioGain.clamped(value), 1)
        }
    }

    func testInterleavedFloatGainPreservesTimingFormatAndOriginalData() throws {
        let original = try floatSample([[0.2, -0.4, 0.8, -0.9]], channels: 2, planar: false)
        let key = "AudioGainTests" as CFString
        CMSetAttachment(original, key: key, value: "preserved" as CFString,
                        attachmentMode: kCMAttachmentMode_ShouldPropagate)
        let before = try readBuffers(original)
        let output = try AudioGain.applying(0.25, to: original)
        assertFloats(try floatValues(output)[0], equal: [0.05, -0.1, 0.2, -0.225])
        XCTAssertEqual(try readBuffers(original), before, "ScreenCaptureKit's original sample must remain untouched")
        XCTAssertEqual(CMSampleBufferGetNumSamples(output), CMSampleBufferGetNumSamples(original))
        XCTAssertEqual(CMSampleBufferGetPresentationTimeStamp(output), CMSampleBufferGetPresentationTimeStamp(original))
        XCTAssertEqual(CMSampleBufferGetDuration(output), CMSampleBufferGetDuration(original))
        XCTAssertEqual(CMSampleBufferGetDecodeTimeStamp(output), CMSampleBufferGetDecodeTimeStamp(original))
        XCTAssertEqual(CMSampleBufferGetOutputPresentationTimeStamp(output), CMSampleBufferGetOutputPresentationTimeStamp(original))
        XCTAssertTrue(CMFormatDescriptionEqual(try XCTUnwrap(CMSampleBufferGetFormatDescription(original)),
                                                otherFormatDescription: try XCTUnwrap(CMSampleBufferGetFormatDescription(output))))
        XCTAssertEqual(CMGetAttachment(output, key: key, attachmentModeOut: nil) as? String, "preserved")
    }

    func testPlanarFloatGainScalesEveryChannelAndPreservesLayout() throws {
        let original = try floatSample([[0.2, -0.4, 0.8], [-0.1, 0.3, -0.6]], channels: 2, planar: true)
        let before = try readBuffers(original)
        let output = try AudioGain.applying(0.25, to: original)
        let values = try floatValues(output)
        XCTAssertEqual(values.count, 2)
        assertFloats(values[0], equal: [0.05, -0.1, 0.2])
        assertFloats(values[1], equal: [-0.025, 0.075, -0.15])
        XCTAssertEqual(try readBuffers(original), before)
    }

    func testMuteBoostAndNonFiniteSamplesAreSafe() throws {
        let original = try floatSample([[0.75, -0.75, .nan, .infinity]], channels: 1, planar: false)
        assertFloats(try floatValues(AudioGain.applying(0, to: original))[0], equal: [0, 0, 0, 0])
        assertFloats(try floatValues(AudioGain.applying(2, to: original))[0], equal: [1, -1, 0, 0])
    }

    func testSignedIntegerFormatsClipWithoutMutatingSource() throws {
        let cases: [(Int, Bool, [UInt8], [UInt8])] = [
            (16, false, [0x00, 0x40, 0x00, 0xC0], [0xFF, 0x7F, 0x00, 0x80]),
            (24, false, [0x00, 0x00, 0x40, 0x00, 0x00, 0xC0], [0xFF, 0xFF, 0x7F, 0x00, 0x00, 0x80]),
            (32, true, [0x40, 0, 0, 0, 0xC0, 0, 0, 0], [0x7F, 0xFF, 0xFF, 0xFF, 0x80, 0, 0, 0])
        ]
        for (bits, bigEndian, source, expected) in cases {
            var stream = AudioStreamBasicDescription(mSampleRate: 44_100, mFormatID: kAudioFormatLinearPCM,
                mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked
                    | (bigEndian ? kAudioFormatFlagIsBigEndian : 0),
                mBytesPerPacket: UInt32(bits / 8), mFramesPerPacket: 1, mBytesPerFrame: UInt32(bits / 8),
                mChannelsPerFrame: 1, mBitsPerChannel: UInt32(bits), mReserved: 0)
            let original = try sample(data: Data(source), stream: &stream, frames: 2)
            let output = try AudioGain.applying(2, to: original)
            XCTAssertEqual(try readBuffers(output), [Data(expected)], "\(bits)-bit integer clipping")
            XCTAssertEqual(try readBuffers(original), [Data(source)])
        }
    }

    func testUnsupportedPaddedIntegerLayoutFailsExplicitly() throws {
        var stream = AudioStreamBasicDescription(mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsAlignedHigh,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4,
            mChannelsPerFrame: 1, mBitsPerChannel: 24, mReserved: 0)
        let original = try sample(data: Data(repeating: 0, count: 8), stream: &stream, frames: 2)
        XCTAssertThrowsError(try AudioGain.applying(0.5, to: original))
    }

    private func floatSample(_ buffers: [[Float]], channels: UInt32, planar: Bool) throws -> CMSampleBuffer {
        let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                                sampleRate: 48_000, channels: channels, interleaved: !planar))
        var stream = format.streamDescription.pointee
        let frameCount = try XCTUnwrap(buffers.first).count / (planar ? 1 : Int(channels))
        let flattened = buffers.flatMap { $0 }
        return try flattened.withUnsafeBytes { bytes in
            try sample(data: Data(bytes), stream: &stream, frames: frameCount)
        }
    }

    private func sample(data: Data, stream: inout AudioStreamBasicDescription, frames: Int) throws -> CMSampleBuffer {
        var description: CMAudioFormatDescription?
        XCTAssertEqual(CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &stream,
            layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil,
            extensions: nil, formatDescriptionOut: &description), noErr)
        var block: CMBlockBuffer?
        XCTAssertEqual(CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil,
            blockLength: data.count, blockAllocator: kCFAllocatorDefault, customBlockSource: nil,
            offsetToData: 0, dataLength: data.count, flags: kCMBlockBufferAssureMemoryNowFlag,
            blockBufferOut: &block), noErr)
        try data.withUnsafeBytes { bytes in
            XCTAssertEqual(CMBlockBufferReplaceDataBytes(with: try XCTUnwrap(bytes.baseAddress),
                blockBuffer: try XCTUnwrap(block), offsetIntoDestination: 0, dataLength: data.count), noErr)
        }
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: CMTimeScale(stream.mSampleRate)),
                                       presentationTimeStamp: CMTime(value: 1234, timescale: 48_000),
                                       decodeTimeStamp: .invalid)
        var output: CMSampleBuffer?
        XCTAssertEqual(CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: block,
            formatDescription: description, sampleCount: frames, sampleTimingEntryCount: 1,
            sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil,
            sampleBufferOut: &output), noErr)
        return try XCTUnwrap(output)
    }

    private func readBuffers(_ sample: CMSampleBuffer) throws -> [Data] {
        let description = try XCTUnwrap(CMSampleBufferGetFormatDescription(sample))
        let stream = try XCTUnwrap(CMAudioFormatDescriptionGetStreamBasicDescription(description)).pointee
        let bufferCount = stream.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
            ? Int(stream.mChannelsPerFrame) : 1
        let list = AudioBufferList.allocate(maximumBuffers: bufferCount)
        let listSize = MemoryLayout<AudioBufferList>.size
            + (bufferCount - 1) * MemoryLayout<AudioBuffer>.stride
        defer { list.unsafeMutablePointer.deallocate() }
        var retained: CMBlockBuffer?
        XCTAssertEqual(CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(sample,
            bufferListSizeNeededOut: nil, bufferListOut: list.unsafeMutablePointer,
            bufferListSize: listSize, blockBufferAllocator: kCFAllocatorDefault,
            blockBufferMemoryAllocator: kCFAllocatorDefault, flags: 0, blockBufferOut: &retained), noErr)
        return try list.map { buffer in
            Data(bytes: try XCTUnwrap(buffer.mData), count: Int(buffer.mDataByteSize))
        }
    }

    private func floatValues(_ sample: CMSampleBuffer) throws -> [[Float]] {
        try readBuffers(sample).map { data in
            data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        }
    }

    private func assertFloats(_ actual: [Float], equal expected: [Float],
                              file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.count, expected.count, file: file, line: line)
        for (value, target) in zip(actual, expected) {
            XCTAssertEqual(value, target, accuracy: 0.00001, file: file, line: line)
        }
    }
}
