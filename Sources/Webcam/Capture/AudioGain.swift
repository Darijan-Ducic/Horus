import AudioToolbox
import CoreMedia
import Foundation

/// Applies gain to private PCM storage; ScreenCaptureKit's shared sample memory is never changed.
enum AudioGain {
    static func clamped(_ gain: Double) -> Double {
        gain.isFinite ? min(2, max(0, gain)) : 1
    }

    /// A disabled capture source produces no callbacks. Physical silence keeps an AAC encoder's
    /// sample count aligned with the host-clock timeline without changing its native input format.
    static func silence(format: CMAudioFormatDescription, frameCount: Int,
                        at timestamp: CMTime) throws -> CMSampleBuffer {
        guard let pointer = CMAudioFormatDescriptionGetStreamBasicDescription(format) else {
            throw AudioGainError.unsupportedFormat
        }
        let stream = pointer.pointee
        let planar = stream.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
        let (bytesPerPlane, overflow) = frameCount.multipliedReportingOverflow(by: Int(stream.mBytesPerFrame))
        let (length, totalOverflow) = bytesPerPlane.multipliedReportingOverflow(by: planar ? Int(stream.mChannelsPerFrame) : 1)
        guard stream.mFormatID == kAudioFormatLinearPCM, stream.mSampleRate > 0,
              stream.mSampleRate <= Double(Int32.max), frameCount > 0,
              stream.mFormatFlags & (kAudioFormatFlagIsFloat | kAudioFormatFlagIsSignedInteger) != 0,
              !overflow, !totalOverflow, length > 0 else { throw AudioGainError.unsupportedFormat }
        var block: CMBlockBuffer?
        try check(CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil,
            blockLength: length, blockAllocator: kCFAllocatorDefault, customBlockSource: nil,
            offsetToData: 0, dataLength: length, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block))
        guard let block else { throw AudioGainError.unsupportedFormat }
        try check(CMBlockBufferFillDataBytes(with: 0, blockBuffer: block, offsetIntoDestination: 0, dataLength: length))
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: CMTimeScale(stream.mSampleRate.rounded())),
                                       presentationTimeStamp: timestamp, decodeTimeStamp: .invalid)
        var frameSize = Int(stream.mBytesPerFrame)
        var output: CMSampleBuffer?
        try withUnsafePointer(to: &frameSize) { size in
            try check(CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: block,
                formatDescription: format, sampleCount: frameCount, sampleTimingEntryCount: 1,
                sampleTimingArray: &timing, sampleSizeEntryCount: planar ? 0 : 1,
                sampleSizeArray: planar ? nil : size, sampleBufferOut: &output))
        }
        guard let output else { throw AudioGainError.unsupportedFormat }
        return output
    }

    static func applying(_ requestedGain: Double, to source: CMSampleBuffer) throws -> CMSampleBuffer {
        let gain = clamped(requestedGain)
        // Unity is lossless and needs no additional audio allocation.
        guard gain != 1 else { return source }
        guard let description = CMSampleBufferGetFormatDescription(source),
              let streamPointer = CMAudioFormatDescriptionGetStreamBasicDescription(description) else {
            throw AudioGainError.unsupportedFormat
        }
        let stream = streamPointer.pointee
        let floating = stream.mFormatFlags & kAudioFormatFlagIsFloat != 0
        let signed = stream.mFormatFlags & kAudioFormatFlagIsSignedInteger != 0
        let planar = stream.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
        let bigEndian = stream.mFormatFlags & kAudioFormatFlagIsBigEndian != 0
        let bits = Int(stream.mBitsPerChannel)
        let scalarBytes = bits / 8
        let channels = Int(stream.mChannelsPerFrame)
        let supported = floating ? [32, 64].contains(bits) : signed && [8, 16, 24, 32].contains(bits)
        guard stream.mFormatID == kAudioFormatLinearPCM, supported, channels > 0,
              Int(stream.mBytesPerFrame) == scalarBytes * (planar ? 1 : channels) else {
            throw AudioGainError.unsupportedFormat
        }
        let frames = CMSampleBufferGetNumSamples(source)
        guard frames > 0 else { return source }
        let (byteCount, overflow) = frames.multipliedReportingOverflow(by: Int(stream.mBytesPerFrame))
        guard !overflow, byteCount > 0, byteCount <= Int(UInt32.max), frames <= Int(Int32.max) else {
            throw AudioGainError.unsupportedFormat
        }

        let buffers = AudioBufferList.allocate(maximumBuffers: planar ? channels : 1)
        var allocations: [UnsafeMutableRawPointer] = []
        defer {
            allocations.forEach { $0.deallocate() }
            buffers.unsafeMutablePointer.deallocate()
        }
        for index in buffers.indices {
            let memory = UnsafeMutableRawPointer.allocate(byteCount: byteCount, alignment: 16)
            allocations.append(memory)
            buffers[index] = AudioBuffer(mNumberChannels: planar ? 1 : stream.mChannelsPerFrame,
                                         mDataByteSize: UInt32(byteCount), mData: memory)
        }
        try check(CMSampleBufferCopyPCMDataIntoAudioBufferList(source, at: 0, frameCount: Int32(frames),
                                                              into: buffers.unsafeMutablePointer))
        for buffer in buffers {
            guard let memory = buffer.mData else { throw AudioGainError.unsupportedFormat }
            let bytes = memory.assumingMemoryBound(to: UInt8.self)
            for offset in stride(from: 0, to: Int(buffer.mDataByteSize), by: scalarBytes) {
                var raw: UInt64 = 0
                for byte in 0..<scalarBytes {
                    let shift = (bigEndian ? scalarBytes - byte - 1 : byte) * 8
                    raw |= UInt64(bytes[offset + byte]) << shift
                }
                let processed: UInt64
                if floating {
                    let value = bits == 32 ? Double(Float(bitPattern: UInt32(raw))) : Double(bitPattern: raw)
                    let scaled = value.isFinite ? min(1, max(-1, value * gain)) : 0
                    processed = bits == 32 ? UInt64(Float(scaled).bitPattern) : scaled.bitPattern
                } else {
                    let shift = 64 - bits
                    let value = Int64(bitPattern: raw << shift) >> shift
                    let minimum = -(Int64(1) << (bits - 1))
                    let maximum = (Int64(1) << (bits - 1)) - 1
                    let scaled = min(Double(maximum), max(Double(minimum), Double(value) * gain)).rounded()
                    processed = UInt64(bitPattern: Int64(scaled))
                }
                for byte in 0..<scalarBytes {
                    let shift = (bigEndian ? scalarBytes - byte - 1 : byte) * 8
                    bytes[offset + byte] = UInt8(truncatingIfNeeded: processed >> shift)
                }
            }
        }

        var timingCount = 0
        try check(CMSampleBufferGetSampleTimingInfoArray(source, entryCount: 0, arrayToFill: nil,
                                                        entriesNeededOut: &timingCount))
        var timing = [CMSampleTimingInfo](repeating: CMSampleTimingInfo(duration: .invalid,
            presentationTimeStamp: .invalid, decodeTimeStamp: .invalid), count: timingCount)
        try timing.withUnsafeMutableBufferPointer { values in
            try check(CMSampleBufferGetSampleTimingInfoArray(source, entryCount: values.count,
                arrayToFill: values.baseAddress, entriesNeededOut: nil))
        }
        var sizeCount = 0
        let sizeStatus = CMSampleBufferGetSampleSizeArray(source, entryCount: 0, arrayToFill: nil,
                                                         entriesNeededOut: &sizeCount)
        // Planar audio has no contiguous per-frame sample sizes; this is a valid PCM layout.
        if sizeStatus != kCMSampleBufferError_BufferHasNoSampleSizes || sizeCount != 0 { try check(sizeStatus) }
        var sizes = [Int](repeating: 0, count: sizeCount)
        if !sizes.isEmpty {
            try sizes.withUnsafeMutableBufferPointer { values in
                try check(CMSampleBufferGetSampleSizeArray(source, entryCount: values.count,
                    arrayToFill: values.baseAddress, entriesNeededOut: nil))
            }
        }
        var output: CMSampleBuffer?
        try timing.withUnsafeBufferPointer { times in
            try sizes.withUnsafeBufferPointer { lengths in
                try check(CMSampleBufferCreate(allocator: kCFAllocatorDefault, dataBuffer: nil,
                    dataReady: false, makeDataReadyCallback: nil, refcon: nil,
                    formatDescription: description, sampleCount: frames,
                    sampleTimingEntryCount: times.count, sampleTimingArray: times.baseAddress,
                    sampleSizeEntryCount: lengths.count, sampleSizeArray: lengths.baseAddress,
                    sampleBufferOut: &output))
            }
        }
        guard let output else { throw AudioGainError.unsupportedFormat }
        try check(CMSampleBufferSetDataBufferFromAudioBufferList(output,
            blockBufferAllocator: kCFAllocatorDefault, blockBufferMemoryAllocator: kCFAllocatorDefault,
            flags: 0, bufferList: buffers.unsafePointer))
        try check(CMSampleBufferSetDataReady(output))
        for mode in [kCMAttachmentMode_ShouldPropagate, kCMAttachmentMode_ShouldNotPropagate] {
            if let attachments = CMCopyDictionaryOfAttachments(allocator: kCFAllocatorDefault,
                                                               target: source, attachmentMode: mode) {
                CMSetAttachments(output, attachments: attachments, attachmentMode: mode)
            }
        }
        let outputTimestamp = CMSampleBufferGetOutputPresentationTimeStamp(source)
        if outputTimestamp.isValid {
            try check(CMSampleBufferSetOutputPresentationTimeStamp(output, newValue: outputTimestamp))
        }
        return output
    }

    private static func check(_ status: OSStatus) throws {
        guard status == noErr else { throw AudioGainError.coreMedia(status) }
    }
}

private enum AudioGainError: LocalizedError {
    case unsupportedFormat
    case coreMedia(OSStatus)

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat:
            return "This audio format could not be processed. Try another microphone or leave Microphone off."
        case .coreMedia(let status):
            return "Audio could not be processed (error \(status))."
        }
    }
}
