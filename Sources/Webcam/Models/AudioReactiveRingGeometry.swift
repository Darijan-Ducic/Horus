import CoreGraphics
import Foundation

/// Shared vector artwork for the native preview and the recorded camera composite.
/// Stroke its open radial marks with rounded white caps, leaving the camera unobstructed.
enum AudioReactiveRingGeometry {
    /// Contains the longer speaking strokes and rounded caps around the normal 220-point face.
    static let padding: CGFloat = 45
    static let referenceDiameter: CGFloat = 220
    static let strokeWidth: CGFloat = 0.82
    /// Centerline reach: 5.5-point gap plus the longest possible 38-point stroke.
    static let maximumOutset: CGFloat = 43.5

    private static let gap: CGFloat = 5.5
    private static let restingLength: CGFloat = 0.8
    private static let strokeCount = 80

    private struct Spoke {
        let angle: Double
        let direction: CGVector
        let texture: Double
    }

    /// Fixed radial positions keep the fine marks stable while the voice changes their length.
    private static let spokes: [Spoke] = (0..<strokeCount).map { index in
        let angle = Double(index) / Double(strokeCount) * .pi * 2 - .pi / 2
        return Spoke(angle: angle,
                     direction: CGVector(dx: cos(angle), dy: sin(angle)),
                     texture: (sin(Double(index) * 2.399963229728653 + 0.9) + 1) / 2)
    }

    /// The face and its anchor retain their original dimensions; only the transparent panel grows.
    static func outerFrame(for faceFrame: CGRect) -> CGRect {
        guard let face = validRect(faceFrame) else { return .zero }
        let inset = padding * min(face.width, face.height) / referenceDiameter
        return face.insetBy(dx: -inset, dy: -inset)
    }

    /// Inverts `outerFrame(for:)`, including when a small display has fitted the face down.
    static func faceFrame(for outerFrame: CGRect) -> CGRect {
        guard let outer = validRect(outerFrame) else { return .zero }
        let inset = padding * min(outer.width, outer.height) / (referenceDiameter + 2 * padding)
        return outer.insetBy(dx: inset, dy: inset)
    }

    /// Level is a voice envelope in 0...1. Host time changes lengths without rotating the marks.
    static func path(around faceRect: CGRect, level: Double, hostTime: Double) -> CGPath {
        let path = CGMutablePath()
        guard let face = validRect(faceRect) else { return path }
        let scale = min(face.width, face.height) / referenceDiameter
        // Give ordinary speech more visual reach while exact silence stays still.
        let activity = pow(level.isFinite ? min(1, max(0, level)) : 0, 0.55)
        let phaseA = phase(hostTime, speed: 0.46)
        let phaseB = phase(hostTime, speed: -0.46 * 1.27)
        let phaseC = phase(hostTime, speed: 0.46 * 0.68)
        let halfWidth = face.width / 2
        let halfHeight = face.height / 2

        func point(_ direction: CGVector, outset: CGFloat) -> CGPoint {
            CGPoint(x: face.midX + direction.dx * (halfWidth + outset),
                    y: face.midY + direction.dy * (halfHeight + outset))
        }

        for spoke in spokes {
            let length: CGFloat
            if activity == 0 {
                // Silence remains completely still, independent of host uptime.
                length = restingLength * scale
            } else {
                let broad = (sin(spoke.angle * 3 + phaseA) + 1) / 2
                let middle = (sin(spoke.angle * 7 + phaseB + 1.4) + 1) / 2
                let detail = (sin(spoke.angle * 13 + phaseC + 0.8) + 1) / 2
                let envelope = 0.46 * broad + 0.31 * middle + 0.17 * detail + 0.06 * spoke.texture
                let speakingLength = 8 + 30 * pow(envelope, 1.35)
                length = CGFloat(Double(restingLength)
                    + activity * (speakingLength - Double(restingLength))) * scale
            }
            path.move(to: point(spoke.direction, outset: gap * scale))
            path.addLine(to: point(spoke.direction, outset: gap * scale + length))
        }
        return path
    }

    private static func phase(_ time: Double, speed: Double) -> Double {
        guard time.isFinite else { return 0 }
        // Reduce each oscillator by its own period so very long uptimes stay finite and seamless.
        return time.truncatingRemainder(dividingBy: 2 * .pi / abs(speed)) * speed
    }

    private static func validRect(_ rect: CGRect) -> CGRect? {
        guard !rect.isNull, !rect.isInfinite,
              rect.origin.x.isFinite, rect.origin.y.isFinite,
              rect.width.isFinite, rect.height.isFinite else { return nil }
        let standardized = rect.standardized
        guard standardized.width > 0, standardized.height > 0 else { return nil }
        return standardized
    }
}
