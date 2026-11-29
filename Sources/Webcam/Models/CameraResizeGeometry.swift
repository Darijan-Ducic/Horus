import CoreGraphics
import Foundation

/// Circular face interactions in the same display coordinates used for camera placement.
enum CameraResizeGeometry {
    enum Region: Equatable {
        case move
        case resize
    }

    static let minimumDiameter: CGFloat = 150
    static let maximumDiameter: CGFloat = 360
    static let defaultDiameter: CGFloat = 220

    static func clampedDiameter(_ diameter: CGFloat) -> CGFloat {
        guard diameter.isFinite else { return defaultDiameter }
        return min(maximumDiameter, max(minimumDiameter, diameter))
    }

    /// The invisible edge band straddles the circumference; the inner disk remains movable.
    static func region(at point: CGPoint, face: CGRect, edgeWidth: CGFloat = 5) -> Region? {
        guard isFinite(point), let face = validFace(face),
              edgeWidth.isFinite, edgeWidth >= 0 else { return nil }
        let radius = face.width / 2
        guard radius > 0 else { return nil }
        let band = min(edgeWidth, radius / 3)
        let distance = hypot(point.x - face.midX, point.y - face.midY)
        guard distance.isFinite, distance <= radius + band else { return nil }
        return distance >= radius - band ? .resize : .move
    }

    /// Uses the initial radial direction and frame for every update, including reversals at limits.
    static func resizedFace(_ initialFace: CGRect, from initialPointer: CGPoint, to pointer: CGPoint,
                            within displayFrame: CGRect) -> CGRect {
        guard let face = validFace(initialFace), isFinite(initialPointer), isFinite(pointer),
              validDisplay(displayFrame) != nil else { return .zero }
        let radialX = initialPointer.x - face.midX
        let radialY = initialPointer.y - face.midY
        let radialLength = hypot(radialX, radialY)
        guard radialLength.isFinite, radialLength > 0 else { return .zero }
        let deltaX = pointer.x - initialPointer.x
        let deltaY = pointer.y - initialPointer.y
        let radialDelta = deltaX * (radialX / radialLength) + deltaY * (radialY / radialLength)
        let requestedDiameter = face.width + 2 * radialDelta
        guard requestedDiameter.isFinite else { return .zero }
        let diameter = clampedDiameter(requestedDiameter)
        let proposed = CGRect(x: face.midX - diameter / 2, y: face.midY - diameter / 2,
                              width: diameter, height: diameter)
        return fittedFace(proposed, within: displayFrame)
    }

    /// Fits the complete scaled artwork, allowing very small displays to reduce the face below the preferred minimum.
    static func fittedFace(_ proposedFace: CGRect, within displayFrame: CGRect) -> CGRect {
        guard let face = validFace(proposedFace), let display = validDisplay(displayFrame) else { return .zero }
        let diameter = clampedDiameter(face.width)
        let preferredFace = CGRect(x: face.midX - diameter / 2, y: face.midY - diameter / 2,
                                   width: diameter, height: diameter)
        let outer = AudioReactiveRingGeometry.outerFrame(for: preferredFace)
        let fittedSize = OverlayGeometry.clampedFrame(outer, within: display, inset: 1).size
        let centeredOuter = CGRect(x: preferredFace.midX - fittedSize.width / 2,
                                   y: preferredFace.midY - fittedSize.height / 2,
                                   width: fittedSize.width, height: fittedSize.height)
        let fittedOuter = OverlayGeometry.clampedFrame(centeredOuter, within: display, inset: 1)
        return AudioReactiveRingGeometry.faceFrame(for: fittedOuter)
    }

    private static func validFace(_ rect: CGRect) -> CGRect? {
        guard isFinite(rect), rect.size.width > 0, rect.size.height > 0,
              abs(rect.width - rect.height) <= max(1, rect.width, rect.height) * 0.000_000_001 else { return nil }
        return rect
    }

    private static func validDisplay(_ rect: CGRect) -> CGRect? {
        guard isFinite(rect), rect.size.width > 0, rect.size.height > 0 else { return nil }
        return rect
    }

    private static func isFinite(_ point: CGPoint) -> Bool {
        point.x.isFinite && point.y.isFinite
    }

    private static func isFinite(_ rect: CGRect) -> Bool {
        !rect.isNull && !rect.isInfinite && isFinite(rect.origin)
            && rect.width.isFinite && rect.height.isFinite
            && rect.minX.isFinite && rect.minY.isFinite && rect.maxX.isFinite && rect.maxY.isFinite
            && rect.midX.isFinite && rect.midY.isFinite
    }
}
