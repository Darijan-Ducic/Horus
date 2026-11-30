import AudioToolbox
import CoreMedia
import XCTest
@testable import Horus

final class MicrophoneSampleTimingTests: XCTestCase {
    func testPositiveClockOffsetMapsPresentationAndDecodeCaptureTimesToHost() throws {
        let fixture = try clock(offset: 55)
        let elapsed = CMTime(value: 17, timescale: 4)
        let captureTime = CMTimeAdd(fixture.sourceAnchor, elapsed)
        let decodeTime = CMTimeSubtract(captureTime, CMTime(value: 1, timescale: 50))
        let original = try sample(presentation: captureTime, decode: decodeTime)

        let converted = try MicrophoneSampleTiming.convertToHostClock(original, from: fixture.timebase)

        assertTime(CMSampleBufferGetPresentationTimeStamp(converted),
                   equals: CMTimeAdd(fixture.hostAnchor, elapsed))
        assertTime(CMSampleBufferGetDecodeTimeStamp(converted),
                   equals: CMTimeSubtract(CMTimeAdd(fixture.hostAnchor, elapsed), CMTime(value: 1, timescale: 50)))
        assertTime(CMSampleBufferGetPresentationTimeStamp(original), equals: captureTime)
        XCTAssertEqual(try payload(converted), try payload(original))
        XCTAssertEqual(CMSampleBufferGetDuration(converted), CMSampleBufferGetDuration(original))
    }

    func testNegativeClockOffsetPreservesAudioDurationAndInvalidDecodeTime() throws {
        let fixture = try clock(offset: -30)
        let elapsed = CMTime(value: 7, timescale: 2)
        let original = try sample(presentation: CMTimeAdd(fixture.sourceAnchor, elapsed))

        let converted = try MicrophoneSampleTiming.convertToHostClock(original, from: fixture.timebase)

        assertTime(CMSampleBufferGetPresentationTimeStamp(converted),
                   equals: CMTimeAdd(fixture.hostAnchor, elapsed))
        XCTAssertFalse(CMSampleBufferGetDecodeTimeStamp(converted).isValid)
        XCTAssertEqual(CMSampleBufferGetDuration(converted), CMSampleBufferGetDuration(original))
        XCTAssertEqual(CMSampleBufferGetNumSamples(converted), CMSampleBufferGetNumSamples(original))
        XCTAssertEqual(try payload(converted), try payload(original))
        XCTAssertTrue(CMFormatDescriptionEqual(
            try XCTUnwrap(CMSampleBufferGetFormatDescription(original)),
            otherFormatDescription: try XCTUnwrap(CMSampleBufferGetFormatDescription(converted))))
    }

    func testHostClockIdentityPreservesCaptureTimeInsteadOfUsingArrivalTime() throws {
        // This historical timestamp makes callback-arrival replacement fail deterministically.
        let presentation = CMTime(value: 123_456, timescale: 1_000)
        let decode = CMTimeSubtract(presentation, CMTime(value: 1, timescale: 100))
        let original = try sample(presentation: presentation, decode: decode)

        let converted = try MicrophoneSampleTiming.convertToHostClock(original,
            from: CMClockGetHostTimeClock())

        assertTime(CMSampleBufferGetPresentationTimeStamp(converted), equals: presentation)
        assertTime(CMSampleBufferGetDecodeTimeStamp(converted), equals: decode)
        XCTAssertEqual(CMSampleBufferGetDuration(converted), CMSampleBufferGetDuration(original))
        XCTAssertEqual(try payload(converted), try payload(original))
    }

    private func clock(offset: Int64) throws -> (timebase: CMTimebase, hostAnchor: CMTime, sourceAnchor: CMTime) {
        var result: CMTimebase?
        XCTAssertEqual(CMTimebaseCreateWithSourceClock(allocator: kCFAllocatorDefault,
            sourceClock: CMClockGetHostTimeClock(), timebaseOut: &result), noErr)
        let timebase = try XCTUnwrap(result)
        let hostAnchor = CMTime(value: 1_000, timescale: 1)
        let sourceAnchor = CMTimeAdd(hostAnchor, CMTime(value: offset, timescale: 1))
        XCTAssertEqual(CMTimebaseSetRateAndAnchorTime(timebase, rate: 1,
            anchorTime: sourceAnchor, immediateSourceTime: hostAnchor), noErr)
        return (timebase, hostAnchor, sourceAnchor)
    }

    private func sample(presentation: CMTime, decode: CMTime = .invalid) throws -> CMSampleBuffer {
        // A single timing entry can carry a valid DTS for one sample. The audio-style
        // multi-sample fixture uses the usual invalid DTS and one shared duration.
        let values: [Float] = decode.isValid ? [0.25] : [0.25, -0.125, 0.5, -0.75]
        let data = values.withUnsafeBytes { Data($0) }
        var stream = AudioStreamBasicDescription(mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4,
            mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0)
        var description: CMAudioFormatDescription?
        XCTAssertEqual(CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &stream,
            layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil,
            extensions: nil, formatDescriptionOut: &description), noErr)
        var result: CMBlockBuffer?
        XCTAssertEqual(CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil,
            blockLength: data.count, blockAllocator: kCFAllocatorDefault, customBlockSource: nil,
            offsetToData: 0, dataLength: data.count, flags: kCMBlockBufferAssureMemoryNowFlag,
            blockBufferOut: &result), noErr)
        let block = try XCTUnwrap(result)
        try data.withUnsafeBytes { bytes in
            XCTAssertEqual(CMBlockBufferReplaceDataBytes(with: try XCTUnwrap(bytes.baseAddress),
                blockBuffer: block, offsetIntoDestination: 0, dataLength: data.count), noErr)
        }
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48_000),
            presentationTimeStamp: presentation, decodeTimeStamp: decode)
        var output: CMSampleBuffer?
        XCTAssertEqual(CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: block,
            formatDescription: description, sampleCount: values.count, sampleTimingEntryCount: 1,
            sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil,
            sampleBufferOut: &output), noErr)
        return try XCTUnwrap(output)
    }

    private func payload(_ sample: CMSampleBuffer) throws -> Data {
        let block = try XCTUnwrap(CMSampleBufferGetDataBuffer(sample))
        var data = Data(count: CMBlockBufferGetDataLength(block))
        try data.withUnsafeMutableBytes { bytes in
            XCTAssertEqual(CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: bytes.count,
                destination: try XCTUnwrap(bytes.baseAddress)), noErr)
        }
        return data
    }

    private func assertTime(_ actual: CMTime, equals expected: CMTime,
                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(actual.isNumeric, file: file, line: line)
        XCTAssertEqual(actual.seconds, expected.seconds, accuracy: 0.000_001, file: file, line: line)
    }
}
