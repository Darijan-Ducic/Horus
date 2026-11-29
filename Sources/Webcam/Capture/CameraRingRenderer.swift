import CoreGraphics
import CoreImage

/// Rasterizes only the small camera surround; the full screen remains on the GPU.
final class CameraRingRenderer {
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
