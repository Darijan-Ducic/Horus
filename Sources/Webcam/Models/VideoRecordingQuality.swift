import CoreGraphics
import CoreMedia
import Foundation

/// Shared capture and encoding targets. Frames retain their actual host-clock timestamps.
enum VideoRecordingQuality {
    static let targetFPS: Int32 = 60
    static let frameDuration = CMTime(value: 1, timescale: targetFPS)
    static let maximumKeyFrameInterval = Int(targetFPS) * 2
    static let maximumKeyFrameIntervalDuration = 2.0

    // Keep laptop Retina pixels while bounding work for larger external displays.
    // Rotate the envelope for portrait displays instead of imposing landscape dimensions.
    private static let maximumLongEdge: CGFloat = 4096
    private static let maximumShortEdge: CGFloat = 2304
    private static let minimumBitrate = 12_000_000
    private static let maximumBitrate = 100_000_000

    /// ScreenCaptureKit supplies content points and their pixel scale. A real display-mode
    /// pixel size is the fallback when that metadata is unavailable or invalid.
    static func resolution(points: CGSize, pixelScale: CGFloat, fallbackPixelSize: CGSize) -> CGSize {
        let scaled = CGSize(width: points.width * pixelScale, height: points.height * pixelScale)
        let pixels = valid(points) && pixelScale.isFinite && pixelScale > 0 && valid(scaled)
            ? scaled : fallbackPixelSize
        guard valid(pixels) else { return CGSize(width: 2, height: 2) }

        let longEdge = max(pixels.width, pixels.height)
        let shortEdge = min(pixels.width, pixels.height)
        let scale = min(1, maximumLongEdge / longEdge, maximumShortEdge / shortEdge)
        func even(_ dimension: CGFloat) -> CGFloat { max(2, floor(dimension * scale / 2) * 2) }
        return CGSize(width: even(pixels.width), height: even(pixels.height))
    }

    /// About one sixth of a bit per pixel per target frame, with bounded file growth.
    /// Floating-point multiplication avoids overflowing for untrusted integer dimensions.
    static func bitrate(width: Int, height: Int) -> Int {
        guard width > 0, height > 0 else { return minimumBitrate }
        let requested = Double(width) * Double(height) * Double(targetFPS) / 6
        return Int(min(Double(maximumBitrate), max(Double(minimumBitrate), requested)))
    }

    private static func valid(_ size: CGSize) -> Bool {
        size.width.isFinite && size.height.isFinite && size.width > 0 && size.height > 0
    }
}
