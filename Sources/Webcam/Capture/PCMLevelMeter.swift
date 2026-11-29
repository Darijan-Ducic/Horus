import AudioToolbox
import CoreMedia
import Foundation

/// Reads the already-captured PCM without changing it or creating an audio output route.
enum PCMLevelMeter {
    struct Measurement: Equatable, Sendable {
        let rms: Double
        let peak: Double
    }

    static func measure(_ sample: CMSampleBuffer) throws -> Measurement {
        guard CMSampleBufferIsValid(sample), CMSampleBufferDataIsReady(sample),
              let description = CMSampleBufferGetFormatDescription(sample),
              let pointer = CMAudioFormatDescriptionGetStreamBasicDescription(description) else {
            throw MeterError.unsupportedFormat
        }
        let stream = pointer.pointee
        let floating = stream.mFormatFlags & kAudioFormatFlagIsFloat != 0
        let signed = stream.mFormatFlags & kAudioFormatFlagIsSignedInteger != 0
        let planar = stream.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
        let bigEndian = stream.mFormatFlags & kAudioFormatFlagIsBigEndian != 0
        let bits = Int(stream.mBitsPerChannel)
        let scalarBytes = bits / 8
        let channels = Int(stream.mChannelsPerFrame)
        let supported = floating ? [32, 64].contains(bits) : signed && [8, 16, 24, 32].contains(bits)
        let (frameBytes, frameOverflow) = scalarBytes.multipliedReportingOverflow(by: planar ? 1 : channels)
        guard stream.mFormatID == kAudioFormatLinearPCM, supported, channels > 0,
              stream.mSampleRate.isFinite, stream.mSampleRate > 0,
              !frameOverflow, Int(stream.mBytesPerFrame) == frameBytes else {
            throw MeterError.unsupportedFormat
        }
        let frames = CMSampleBufferGetNumSamples(sample)
        guard frames > 0 else { return Measurement(rms: 0, peak: 0) }
        let (byteCount, byteOverflow) = frames.multipliedReportingOverflow(by: frameBytes)
        let (scalarCount, scalarOverflow) = frames.multipliedReportingOverflow(by: channels)
        guard !byteOverflow, !scalarOverflow, byteCount > 0,
              byteCount <= Int(UInt32.max), scalarCount > 0 else {
            throw MeterError.unsupportedFormat
        }

        let bufferCount = planar ? channels : 1
        let (extraSize, listOverflow) = (bufferCount - 1)
            .multipliedReportingOverflow(by: MemoryLayout<AudioBuffer>.stride)
        let (listSize, sizeOverflow) = MemoryLayout<AudioBufferList>.size.addingReportingOverflow(extraSize)
        guard !listOverflow, !sizeOverflow else { throw MeterError.unsupportedFormat }
        let buffers = AudioBufferList.allocate(maximumBuffers: bufferCount)
        defer { buffers.unsafeMutablePointer.deallocate() }
        var retainedBlock: CMBlockBuffer?
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(sample,
            bufferListSizeNeededOut: nil, bufferListOut: buffers.unsafeMutablePointer,
            bufferListSize: listSize, blockBufferAllocator: kCFAllocatorDefault,
            blockBufferMemoryAllocator: kCFAllocatorDefault, flags: 0, blockBufferOut: &retainedBlock)
        guard status == noErr else { throw MeterError.coreMedia(status) }

        // The returned pointers borrow storage owned by retainedBlock for this entire scan.
        return try withExtendedLifetime(retainedBlock) {
            guard buffers.count == bufferCount else { throw MeterError.unsupportedFormat }
            var sumSquares: Double = 0
            var peak: Double = 0
            for buffer in buffers {
                guard buffer.mNumberChannels == (planar ? 1 : stream.mChannelsPerFrame),
                      Int(buffer.mDataByteSize) >= byteCount, let data = buffer.mData else {
                    throw MeterError.unsupportedFormat
                }
                let bytes = data.assumingMemoryBound(to: UInt8.self)
                for offset in stride(from: 0, to: byteCount, by: scalarBytes) {
                    var raw: UInt64 = 0
                    for byte in 0..<scalarBytes {
                        let shift = (bigEndian ? scalarBytes - byte - 1 : byte) * 8
                        raw |= UInt64(bytes[offset + byte]) << shift
                    }
                    let normalized: Double
                    if floating {
                        let value = bits == 32 ? Double(Float(bitPattern: UInt32(raw))) : Double(bitPattern: raw)
                        normalized = value.isFinite ? min(1, max(-1, value)) : 0
                    } else {
                        let shift = 64 - bits
                        let value = Int64(bitPattern: raw << shift) >> shift
                        normalized = Double(value) / Double(Int64(1) << (bits - 1))
                    }
                    sumSquares += normalized * normalized
                    peak = max(peak, abs(normalized))
                }
            }
            return Measurement(rms: sqrt(sumSquares / Double(scalarCount)), peak: peak)
        }
    }

    private enum MeterError: Error {
        case unsupportedFormat
        case coreMedia(OSStatus)
    }
}
