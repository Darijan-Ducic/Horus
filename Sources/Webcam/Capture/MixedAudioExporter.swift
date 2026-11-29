import AVFoundation

/// Mixes the two captured audio routes without asking an encoder to touch video.
enum MixedAudioExporter {
    static func export(source: URL, to destination: URL) async throws {
        try Task.checkCancellation()
        let asset = AVURLAsset(url: source)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        guard audioTracks.count > 1 else {
            try Task.checkCancellation()
            try FileManager.default.copyItem(at: source, to: destination)
            return
        }

        // Keep every intermediate (including AVFoundation's sidecars) in one owned folder.
        // The caller's original movie remains available if either export fails or is cancelled.
        let scratch = destination.deletingLastPathComponent()
            .appendingPathComponent(".HorusAudioMix-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let audioURL = scratch.appendingPathComponent("audio.m4a")
        let movieURL = scratch.appendingPathComponent("movie.mp4")
        let duration = try await asset.load(.duration)

        let audioComposition = AVMutableComposition()
        let audioMix = AVMutableAudioMix()
        var parameters: [AVAudioMixInputParameters] = []
        for track in audioTracks {
            let copy = try await insert(track, into: audioComposition)
            let input = AVMutableAudioMixInputParameters(track: copy)
            input.setVolume(1, at: .zero)
            parameters.append(input)
        }
        audioMix.inputParameters = parameters
        guard let audioExporter = AVAssetExportSession(asset: audioComposition,
                                                       presetName: AVAssetExportPresetAppleM4A) else {
            throw ExportError.unavailable
        }
        audioExporter.audioMix = audioMix
        // Export only the audio composition's real timeline. The original video below
        // retains any recording tail after the last captured audio sample.
        try await run(audioExporter, to: audioURL, as: .m4a)

        let movieComposition = AVMutableComposition()
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard !videoTracks.isEmpty else { throw ExportError.missingVideo }
        for track in videoTracks {
            let copy = try await insert(track, into: movieComposition)
            copy.preferredTransform = try await track.load(.preferredTransform)
        }
        let mixedAsset = AVURLAsset(url: audioURL)
        let mixedTracks = try await mixedAsset.loadTracks(withMediaType: .audio)
        guard mixedTracks.count == 1, let mixedTrack = mixedTracks.first else {
            throw ExportError.missingAudio
        }
        _ = try await insert(mixedTrack, into: movieComposition)
        guard let movieExporter = AVAssetExportSession(asset: movieComposition,
                                                       presetName: AVAssetExportPresetPassthrough) else {
            throw ExportError.unavailable
        }
        movieExporter.timeRange = CMTimeRange(start: .zero, duration: duration)
        movieExporter.shouldOptimizeForNetworkUse = true
        try await run(movieExporter, to: movieURL, as: .mp4)
        try Task.checkCancellation()
        try FileManager.default.moveItem(at: movieURL, to: destination)
    }

    private static func insert(_ track: AVAssetTrack, into composition: AVMutableComposition) async throws
        -> AVMutableCompositionTrack {
        let timeRange = try await track.load(.timeRange)
        guard let copy = composition.addMutableTrack(withMediaType: track.mediaType,
                                                     preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ExportError.unavailable
        }
        copy.naturalTimeScale = try await track.load(.naturalTimeScale)
        // A late first audio callback must stay late rather than moving to movie time zero.
        try copy.insertTimeRange(timeRange, of: track, at: timeRange.start)
        return copy
    }

    private static func run(_ exporter: AVAssetExportSession, to url: URL, as type: AVFileType) async throws {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try await exporter.export(to: url, as: type)
            try Task.checkCancellation()
        } onCancel: {
            exporter.cancelExport()
        }
    }

    private enum ExportError: LocalizedError {
        case unavailable, missingVideo, missingAudio

        var errorDescription: String? {
            switch self {
            case .unavailable: return "The audio mix could not be configured. The captured video was preserved."
            case .missingVideo: return "The captured movie has no readable video track."
            case .missingAudio: return "The audio mix did not produce a readable audio track. The captured video was preserved."
            }
        }
    }
}
