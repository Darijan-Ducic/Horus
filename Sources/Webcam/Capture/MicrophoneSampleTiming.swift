import CoreMedia
import Foundation

/// AVCaptureOutput timestamps belong to the session's synchronization clock. The movie
/// writer uses the host clock, so convert capture time without substituting callback arrival time.
enum MicrophoneSampleTiming {
    static func convertToHostClock(_ sample: CMSampleBuffer,
                                   from sourceClock: CMClockOrTimebase) throws -> CMSampleBuffer {
        guard CMSampleBufferIsValid(sample) else { throw MicrophoneSampleTimingError.invalidSample }
        var count: CMItemCount = 0
        try check(CMSampleBufferGetSampleTimingInfoArray(sample, entryCount: 0,
            arrayToFill: nil, entriesNeededOut: &count))
        guard count > 0 else { throw MicrophoneSampleTimingError.missingTiming }
        var timing = [CMSampleTimingInfo](repeating: CMSampleTimingInfo(
            duration: .invalid, presentationTimeStamp: .invalid, decodeTimeStamp: .invalid), count: count)
        try timing.withUnsafeMutableBufferPointer { entries in
            try check(CMSampleBufferGetSampleTimingInfoArray(sample, entryCount: count,
                arrayToFill: entries.baseAddress, entriesNeededOut: nil))
        }

        let hostClock = CMClockGetHostTimeClock()
        for index in timing.indices {
            let presentation = CMSyncConvertTime(timing[index].presentationTimeStamp,
                                                 from: sourceClock, to: hostClock)
            guard presentation.isNumeric, presentation.seconds.isFinite else {
                throw MicrophoneSampleTimingError.invalidPresentationTime
            }
            timing[index].presentationTimeStamp = presentation
            if timing[index].decodeTimeStamp.isValid {
                let decode = CMSyncConvertTime(timing[index].decodeTimeStamp,
                                               from: sourceClock, to: hostClock)
                guard decode.isNumeric, decode.seconds.isFinite else {
                    throw MicrophoneSampleTimingError.invalidDecodeTime
                }
                timing[index].decodeTimeStamp = decode
            }
            // Duration describes the captured audio samples; only clock coordinates change.
        }

        var converted: CMSampleBuffer?
        try timing.withUnsafeBufferPointer { entries in
            try check(CMSampleBufferCreateCopyWithNewTiming(allocator: kCFAllocatorDefault,
                sampleBuffer: sample, sampleTimingEntryCount: count,
                sampleTimingArray: entries.baseAddress, sampleBufferOut: &converted))
        }
        guard let converted else { throw MicrophoneSampleTimingError.copyFailed }
        return converted
    }

    private static func check(_ status: OSStatus) throws {
        guard status == noErr else { throw MicrophoneSampleTimingError.coreMedia(status) }
    }
}

enum MicrophoneSampleTimingError: LocalizedError, Equatable {
    case invalidSample, missingTiming, invalidPresentationTime, invalidDecodeTime, copyFailed
    case coreMedia(OSStatus)

    var errorDescription: String? {
        switch self {
        case .invalidSample: return "The microphone supplied an invalid audio buffer."
        case .missingTiming: return "The microphone supplied audio without capture timing."
        case .invalidPresentationTime, .invalidDecodeTime:
            return "The microphone capture time could not be synchronized with the recording."
        case .copyFailed: return "The microphone audio timing could not be copied."
        case .coreMedia(let status): return "The microphone audio timing could not be read or copied (\(status))."
        }
    }
}
