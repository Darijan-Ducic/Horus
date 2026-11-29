import AudioToolbox
import AVFoundation
import XCTest
@testable import Horus

final class PCMLevelMeterTests: XCTestCase {
    func testFloatingFormatsHandleBothLayoutsAndEndiannessWithoutChannelCancellation() throws {
        for bits in [32, 64] {
            for planar in [false, true] {
                for bigEndian in [false, true] {
                    let original = try sample(values: [[0.5, -0.5, 0.5], [-0.5, 0.5, -0.5]],
                        bits: bits, floating: true, planar: planar, bigEndian: bigEndian)
                    let before = try readBuffers(original)
                    let measurement = try PCMLevelMeter.measure(original)
                    XCTAssertEqual(measurement.rms, 0.5, accuracy: 0.000001)
                    XCTAssertEqual(measurement.peak, 0.5, accuracy: 0.000001)
                    XCTAssertEqual(try readBuffers(original), before, "Metering must preserve capture-owned PCM")
                }
            }
        }
    }

    func testSignedIntegerFormatsNormalizeEveryChannelForBothLayoutsAndEndianness() throws {
        for bits in [8, 16, 24, 32] {
            for planar in [false, true] {
                for bigEndian in [false, true] {
                    let original = try sample(values: [[-1, 0.5, 0, -0.5], [0, -0.5, -1, 0.5]],
                        bits: bits, floating: false, planar: planar, bigEndian: bigEndian)
                    let before = try readBuffers(original)
                    let measurement = try PCMLevelMeter.measure(original)
                    XCTAssertEqual(measurement.rms, sqrt(0.375), accuracy: 0.000001)
                    XCTAssertEqual(measurement.peak, 1, accuracy: 0.000001)
                    XCTAssertEqual(try readBuffers(original), before)
                }
            }
        }
    }

    func testNonFiniteAndOutOfRangeFloatingSamplesProduceFiniteClampedLevels() throws {
        for bits in [32, 64] {
            let original = try sample(values: [[2, -2, .nan, .infinity, -.infinity, 0]],
                bits: bits, floating: true)
            let before = try readBuffers(original)
            let measurement = try PCMLevelMeter.measure(original)
            XCTAssertEqual(measurement.rms, sqrt(2.0 / 6), accuracy: 0.000001)
            XCTAssertEqual(measurement.peak, 1)
            XCTAssertEqual(try readBuffers(original), before)
        }
    }

    func testSilenceProducesZero() throws {
        let original = try sample(values: [[0, 0, 0], [0, 0, 0]], bits: 32,
                                  floating: true, planar: true)
        XCTAssertEqual(try PCMLevelMeter.measure(original), PCMLevelMeter.Measurement(rms: 0, peak: 0))
    }

    func testUnsupportedPaddedIntegerLayoutThrowsWithoutChangingItsData() throws {
        var stream = AudioStreamBasicDescription(mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsAlignedHigh,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4,
            mChannelsPerFrame: 1, mBitsPerChannel: 24, mReserved: 0)
        let original = try sample(data: Data(repeating: 0x42, count: 8), stream: &stream, frames: 2)
        let before = try readBuffers(original)
        XCTAssertThrowsError(try PCMLevelMeter.measure(original))
        XCTAssertEqual(try readBuffers(original), before)
    }

    private func sample(values: [[Double]], bits: Int, floating: Bool,
                        planar: Bool = false, bigEndian: Bool = false) throws -> CMSampleBuffer {
        let frames = try XCTUnwrap(values.first).count
        let channels = values.count
        XCTAssertTrue(values.allSatisfy { $0.count == frames })
        let ordered = planar ? values.flatMap { $0 }
            : (0..<frames).flatMap { frame in values.map { $0[frame] } }
        let scalarBytes = bits / 8
        var bytes: [UInt8] = []
        for value in ordered {
            let raw: UInt64
            if floating {
                raw = bits == 32 ? UInt64(Float(value).bitPattern) : value.bitPattern
            } else {
                raw = UInt64(bitPattern: Int64(value * Double(Int64(1) << (bits - 1))))
            }
            for byte in 0..<scalarBytes {
                let shift = (bigEndian ? scalarBytes - byte - 1 : byte) * 8
                bytes.append(UInt8(truncatingIfNeeded: raw >> shift))
            }
        }
        let frameBytes = UInt32(scalarBytes * (planar ? 1 : channels))
        var stream = AudioStreamBasicDescription(mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: (floating ? kAudioFormatFlagIsFloat : kAudioFormatFlagIsSignedInteger)
                | kAudioFormatFlagIsPacked | (planar ? kAudioFormatFlagIsNonInterleaved : 0)
                | (bigEndian ? kAudioFormatFlagIsBigEndian : 0),
            mBytesPerPacket: frameBytes, mFramesPerPacket: 1, mBytesPerFrame: frameBytes,
            mChannelsPerFrame: UInt32(channels), mBitsPerChannel: UInt32(bits), mReserved: 0)
        return try sample(data: Data(bytes), stream: &stream, frames: frames)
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
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48_000),
                                       presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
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
        let buffers = AudioBufferList.allocate(maximumBuffers: bufferCount)
        defer { buffers.unsafeMutablePointer.deallocate() }
        var retained: CMBlockBuffer?
        XCTAssertEqual(CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(sample,
            bufferListSizeNeededOut: nil, bufferListOut: buffers.unsafeMutablePointer,
            bufferListSize: MemoryLayout<AudioBufferList>.size + (bufferCount - 1) * MemoryLayout<AudioBuffer>.stride,
            blockBufferAllocator: kCFAllocatorDefault, blockBufferMemoryAllocator: kCFAllocatorDefault,
            flags: 0, blockBufferOut: &retained), noErr)
        return try withExtendedLifetime(retained) {
            try buffers.map { Data(bytes: try XCTUnwrap($0.mData), count: Int($0.mDataByteSize)) }
        }
    }
}
