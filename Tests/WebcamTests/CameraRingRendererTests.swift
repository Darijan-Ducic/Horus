import CoreGraphics
import CoreImage
import XCTest
@testable import Horus

final class CameraRingRendererTests: XCTestCase {
    func testQuietImageIsReusedAcrossHostTimes() throws {
        let renderer = CameraRingRenderer()
        let face = CGRect(x: 45, y: 45, width: 220, height: 220)
        let first = try XCTUnwrap(renderer.image(around: face,
            frame: CameraEffectFrame(level: 0, hostTime: 1)))

        for time in [2.1, 40, 98_765.25] {
            let later = try XCTUnwrap(renderer.image(around: face,
                frame: CameraEffectFrame(level: 0, hostTime: time)))
            XCTAssertTrue(first === later, "Stationary quiet artwork should reuse its complete image")
        }
    }

    func testQuietCacheTracksDestinationAndGeometryWithoutRestoringHiddenArtwork() throws {
        let renderer = CameraRingRenderer()
        let baseline = OriginalCameraRingRenderer()
        let context = CIContext(options: [.cacheIntermediates: false])
        let faces = [
            CGRect(x: 45, y: 45, width: 220.1, height: 220.1),
            CGRect(x: -11.25, y: 73.125, width: 220.1, height: 220.1),
            // Both fractional diameters occupy a 311-pixel bitmap, but differ in local artwork.
            CGRect(x: -11.25, y: 73.125, width: 220.2, height: 220.2),
            CGRect(x: -11.25, y: 73.125, width: 360, height: 360),
        ]
        var previous: CIImage?
        for face in faces {
            let image = try XCTUnwrap(renderer.image(around: face, frame: .quiet))
            let expected = try XCTUnwrap(baseline.image(around: face, frame: .quiet))
            if let previous { XCTAssertFalse(image === previous) }
            assertSamePixels(image, expected, context: context)
            let later = try XCTUnwrap(renderer.image(around: face,
                frame: CameraEffectFrame(level: 0, hostTime: 99)))
            XCTAssertTrue(image === later)
            XCTAssertNil(renderer.image(around: face, frame: .hidden))
            let visibleAgain = try XCTUnwrap(renderer.image(around: face, frame: .quiet))
            assertSamePixels(visibleAgain, expected, context: context)
            previous = visibleAgain
        }
    }

    func testSpeechReleasesPreviousQuietArtworkAndRestoresExactQuietPixels() throws {
        let renderer = CameraRingRenderer()
        let context = CIContext(options: [.cacheIntermediates: false])
        let face = CGRect(x: 61.375, y: -14.125, width: 440, height: 440)
        let quiet = try XCTUnwrap(renderer.image(around: face, frame: .quiet))
        let quietPixels = pixels(of: quiet, context: context)
        let voice = try XCTUnwrap(renderer.image(around: face,
            frame: CameraEffectFrame(level: 0.7, hostTime: 2.1)))
        XCTAssertTrue(pixels(of: voice, context: context) != quietPixels,
                      "Voice should change the quiet raster pixels")
        XCTAssertNil(renderer.image(around: face, frame: .hidden))

        let restored = try XCTUnwrap(renderer.image(around: face,
            frame: CameraEffectFrame(level: 0, hostTime: 3)))
        XCTAssertFalse(restored === quiet, "Speech should discard the obsolete quiet cache")
        XCTAssertTrue(pixels(of: restored, context: context) == quietPixels,
                      "Restored quiet raster pixels should match the original quiet image")
        let later = try XCTUnwrap(renderer.image(around: face,
            frame: CameraEffectFrame(level: 0, hostTime: 4)))
        XCTAssertTrue(later === restored)
    }

    func testUnencodedPixelsMatchOriginalRendererThroughQuietVoiceAndFractionalGeometry() throws {
        let renderer = CameraRingRenderer()
        let baseline = OriginalCameraRingRenderer()
        let context = CIContext(options: [.cacheIntermediates: false])
        let frames: [CameraEffectFrame] = [
            .quiet,
            CameraEffectFrame(level: 0, hostTime: 123),
            CameraEffectFrame(level: 0.01, hostTime: 0.3),
            CameraEffectFrame(level: 0.35, hostTime: 2.1),
            CameraEffectFrame(level: 1, hostTime: 12.5),
            .hidden,
            CameraEffectFrame(level: 0, hostTime: 100),
        ]
        for scale in [CGFloat(1), 2] {
            for diameter in [CGFloat(150), 220, 360] {
                let face = CGRect(x: -31.375, y: 47.125,
                    width: diameter * scale, height: diameter * scale)
                for frame in frames {
                    let image = renderer.image(around: face, frame: frame)
                    let expected = baseline.image(around: face, frame: frame)
                    if frame.isVisible {
                        assertSamePixels(try XCTUnwrap(image), try XCTUnwrap(expected), context: context)
                    } else {
                        XCTAssertNil(image)
                        XCTAssertNil(expected)
                    }
                }
            }
        }
    }

    private func assertSamePixels(_ image: CIImage, _ expected: CIImage, context: CIContext,
                                  file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(image.extent, expected.extent, file: file, line: line)
        XCTAssertTrue(pixels(of: image, context: context) == pixels(of: expected, context: context),
                      "Ring raster pixels changed from the original renderer", file: file, line: line)
    }

    private func pixels(of image: CIImage, context: CIContext) -> [UInt8] {
        let bounds = image.extent.integral
        let rowBytes = Int(bounds.width) * 4
        var pixels = [UInt8](repeating: 0, count: rowBytes * Int(bounds.height))
        pixels.withUnsafeMutableBytes { bytes in
            context.render(image, toBitmap: bytes.baseAddress!, rowBytes: rowBytes,
                           bounds: bounds, format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        }
        return pixels
    }
}

/// Frozen pre-optimization rasterizer: compare unencoded pixels before any H.264 loss.
private final class OriginalCameraRingRenderer {
    private var context: CGContext?
    private var localFace = CGRect.zero
    private var quietImage: CGImage?

    func image(around face: CGRect, frame: CameraEffectFrame) -> CIImage? {
        guard frame.isVisible else { return nil }
        let outer = AudioReactiveRingGeometry.outerFrame(for: face)
        guard !outer.isEmpty, outer.width.isFinite, outer.height.isFinite,
              outer.width <= 8192, outer.height <= 8192 else { return nil }
        let width = Int(ceil(outer.width)), height = Int(ceil(outer.height))
        guard width > 0, height > 0, width <= 8192, height <= 8192 else { return nil }
        let local = face.offsetBy(dx: -outer.minX, dy: -outer.minY)
        if context?.width != width || context?.height != height || localFace != local {
            context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            localFace = local
            quietImage = nil
        }
        guard let context else { return nil }
        let image: CGImage
        if frame.level == 0, let quietImage {
            image = quietImage
        } else {
            context.clear(CGRect(x: 0, y: 0, width: width, height: height))
            context.setStrokeColor(CGColor(gray: 1, alpha: 1))
            context.setLineWidth(AudioReactiveRingGeometry.strokeWidth
                * min(face.width, face.height) / AudioReactiveRingGeometry.referenceDiameter)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.addPath(AudioReactiveRingGeometry.path(around: localFace,
                level: frame.level, hostTime: frame.hostTime))
            context.strokePath()
            guard let rendered = context.makeImage() else { return nil }
            image = rendered
            if frame.level == 0 { quietImage = rendered }
        }
        return CIImage(cgImage: image).transformed(by:
            CGAffineTransform(translationX: outer.minX, y: outer.minY))
    }
}
