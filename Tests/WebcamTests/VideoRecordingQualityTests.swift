import CoreGraphics
import CoreMedia
import XCTest
@testable import Horus

final class VideoRecordingQualityTests: XCTestCase {
    func testRetinaContentUsesCapturePixelsInsteadOfLogicalDisplaySize() {
        let output = VideoRecordingQuality.resolution(
            points: CGSize(width: 1470, height: 956), pixelScale: 2,
            fallbackPixelSize: CGSize(width: 1470, height: 956))
        XCTAssertEqual(output, CGSize(width: 2940, height: 1912))
    }

    func testValidCaptureMetadataTakesPrecedenceOverDisplayModeFallback() {
        let output = VideoRecordingQuality.resolution(
            points: CGSize(width: 1512, height: 982), pixelScale: 2,
            fallbackPixelSize: CGSize(width: 3840, height: 2160))
        XCTAssertEqual(output, CGSize(width: 3024, height: 1964))
    }

    func testInvalidCaptureMetadataUsesDisplayModePixelSize() {
        let fallback = CGSize(width: 2940, height: 1912)
        let points = CGSize(width: 1470, height: 956)
        for scale in [CGFloat.zero, -1, .nan, .infinity] {
            XCTAssertEqual(VideoRecordingQuality.resolution(
                points: points, pixelScale: scale, fallbackPixelSize: fallback), fallback)
        }
        for invalid in [CGSize.zero, CGSize(width: -1, height: 956),
                        CGSize(width: CGFloat.infinity, height: 956), CGSize(width: 1470, height: CGFloat.nan)] {
            XCTAssertEqual(VideoRecordingQuality.resolution(
                points: invalid, pixelScale: 2, fallbackPixelSize: fallback), fallback)
        }
        XCTAssertEqual(VideoRecordingQuality.resolution(
            points: CGSize(width: CGFloat.greatestFiniteMagnitude, height: 956), pixelScale: 2,
            fallbackPixelSize: fallback), fallback)
    }

    func testFourKClassEnvelopeRotatesForPortraitAndBoundsSquareDisplays() {
        for (input, expected) in [
            (CGSize(width: 5120, height: 2880), CGSize(width: 4096, height: 2304)),
            (CGSize(width: 2880, height: 5120), CGSize(width: 2304, height: 4096)),
            (CGSize(width: 4096, height: 4096), CGSize(width: 2304, height: 2304)),
            (CGSize(width: 5120, height: 1440), CGSize(width: 4096, height: 1152)),
            (CGSize(width: 1440, height: 5120), CGSize(width: 1152, height: 4096)),
        ] {
            XCTAssertEqual(VideoRecordingQuality.resolution(
                points: input, pixelScale: 1, fallbackPixelSize: .zero), expected)
        }
    }

    func testResolutionRoundsDownToEvenPixelsWithoutUpscaling() {
        for (input, expected) in [
            (CGSize(width: 1919, height: 1079), CGSize(width: 1918, height: 1078)),
            (CGSize(width: 1280, height: 720), CGSize(width: 1280, height: 720)),
            (CGSize(width: 3456, height: 2234), CGSize(width: 3456, height: 2234)),
        ] {
            XCTAssertEqual(VideoRecordingQuality.resolution(
                points: input, pixelScale: 1, fallbackPixelSize: .zero), expected)
        }
    }

    func testScaledResolutionPreservesAspectRatioWithinEvenPixelRounding() {
        for input in [CGSize(width: 6016, height: 3384), CGSize(width: 4096, height: 3072),
                      CGSize(width: 3072, height: 4096), CGSize(width: 7001, height: 1201)] {
            let output = VideoRecordingQuality.resolution(points: input, pixelScale: 1, fallbackPixelSize: .zero)
            XCTAssertEqual(output.width.truncatingRemainder(dividingBy: 2), 0)
            XCTAssertEqual(output.height.truncatingRemainder(dividingBy: 2), 0)
            XCTAssertLessThanOrEqual(max(output.width, output.height), 4096)
            XCTAssertLessThanOrEqual(min(output.width, output.height), 2304)
            XCTAssertLessThanOrEqual(output.width, input.width)
            XCTAssertLessThanOrEqual(output.height, input.height)
            XCTAssertEqual(output.width / input.width, output.height / input.height,
                           accuracy: 2 / min(input.width, input.height))
        }
    }

    func testInvalidAndTinySizesUseMinimumEncoderDimensions() {
        for input in [CGSize.zero, CGSize(width: -1, height: 20),
                      CGSize(width: CGFloat.infinity, height: 20), CGSize(width: CGFloat.nan, height: 20)] {
            XCTAssertEqual(VideoRecordingQuality.resolution(
                points: .zero, pixelScale: 2, fallbackPixelSize: input), CGSize(width: 2, height: 2))
        }
        XCTAssertEqual(VideoRecordingQuality.resolution(
            points: CGSize(width: 1, height: 1), pixelScale: 1, fallbackPixelSize: .zero),
                       CGSize(width: 2, height: 2))
    }

    func testBitrateGivesRetinaAndHDVideoAFrameRateAwareBudget() {
        XCTAssertEqual(VideoRecordingQuality.bitrate(width: 2940, height: 1912), 56_212_800)
        XCTAssertEqual(VideoRecordingQuality.bitrate(width: 1920, height: 1080), 20_736_000)
        XCTAssertEqual(VideoRecordingQuality.bitrate(width: 4096, height: 2304), 94_371_840)
    }

    func testBitrateBoundsSmallLargeAndInvalidDimensionsWithoutIntegerOverflow() {
        XCTAssertEqual(VideoRecordingQuality.bitrate(width: 320, height: 180), 12_000_000)
        XCTAssertEqual(VideoRecordingQuality.bitrate(width: 0, height: 1080), 12_000_000)
        XCTAssertEqual(VideoRecordingQuality.bitrate(width: -1, height: 1080), 12_000_000)
        XCTAssertEqual(VideoRecordingQuality.bitrate(width: Int.max, height: Int.max), 100_000_000)
    }

    func testCaptureEncodingAndKeyframesShareTheSixtyFPSTarget() {
        XCTAssertEqual(VideoRecordingQuality.targetFPS, 60)
        XCTAssertEqual(VideoRecordingQuality.frameDuration, CMTime(value: 1, timescale: 60))
        XCTAssertEqual(VideoRecordingQuality.maximumKeyFrameInterval, 120)
        XCTAssertEqual(VideoRecordingQuality.maximumKeyFrameIntervalDuration, 2)
    }
}
