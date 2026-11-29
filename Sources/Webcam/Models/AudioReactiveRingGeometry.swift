import CoreGraphics
import Foundation

/// Shared vector artwork for the native preview and the recorded camera composite.
/// Fill this compound path with the even-odd rule to leave the camera unobstructed.
enum AudioReactiveRingGeometry {
    /// Includes the outer contour and its white halo, at the normal 220-point face size.
    static let padding: CGFloat = 22
    static let referenceDiameter: CGFloat = 220
    static let maximumOutset: CGFloat = 20.5

    private static let restingOutset: CGFloat = 0.8
    private static let speakingOutset: CGFloat = 2.5
    private static let toothCount = 40

    private struct Tooth {
        let angle: Double
        let root: CGVector
        let tip: CGVector
        let variation: CGFloat
    }

    /// Fixed irregular spacing avoids the sparkle caused by generating new random teeth per frame.
    private static let teeth: [Tooth] = (0..<toothCount).map { index in
        let angle = Double(index) * 2 * .pi / Double(toothCount)
        let seed = sin(Double(index) * 12.9898 + 78.233) * 43_758.5453
        let variation = seed - floor(seed)
        let tipAngle = angle + (0.36 + 0.28 * variation) * 2 * .pi / Double(toothCount)
        return Tooth(angle: angle,
                     root: CGVector(dx: cos(angle), dy: sin(angle)),
                     tip: CGVector(dx: cos(tipAngle), dy: sin(tipAngle)),
                     variation: CGFloat(0.88 + 0.12 * variation))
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

    /// Level is a voice envelope in 0...1. Host time animates heights without rotating the teeth.
    static func path(around faceRect: CGRect, level: Double, hostTime: Double) -> CGPath {
        let path = CGMutablePath()
        guard let face = validRect(faceRect) else { return path }
        let scale = min(face.width, face.height) / referenceDiameter
        let amplitude = CGFloat(level.isFinite ? min(1, max(0, level)) : 0)
        let resting = restingOutset * scale

        if amplitude == 0 {
            path.addEllipse(in: face.insetBy(dx: -resting, dy: -resting))
        } else {
            let phaseA = phase(hostTime, speed: 0.82)
            let phaseB = phase(hostTime, speed: -0.57)
            let phaseC = phase(hostTime, speed: 1.11)
            // The black base thickens with the voice, keeping the crown visibly connected
            // even after its white halo is stroked. Fewer, broader teeth read clearly at size.
            let baseOutset = resting + (speakingOutset - restingOutset) * scale * amplitude
            let height = (maximumOutset * scale - baseOutset) * amplitude
            let halfWidth = face.width / 2
            let halfHeight = face.height / 2

            func point(_ direction: CGVector, outset: CGFloat) -> CGPoint {
                CGPoint(x: face.midX + direction.dx * (halfWidth + outset),
                        y: face.midY + direction.dy * (halfHeight + outset))
            }

            for (index, tooth) in teeth.enumerated() {
                let root = point(tooth.root, outset: baseOutset)
                if index == 0 { path.move(to: root) }
                else { path.addLine(to: root) }
                // Integer angular frequencies join cleanly at the seam. Independent time phases
                // change the crown slowly while the audio envelope provides the immediate motion.
                let shape = 0.5 + 0.27 * sin(5 * tooth.angle + phaseA)
                    + 0.16 * sin(13 * tooth.angle + phaseB)
                    + 0.07 * sin(29 * tooth.angle + phaseC)
                let spike = height * tooth.variation * CGFloat(0.64 + 0.36 * shape)
                path.addLine(to: point(tooth.tip, outset: baseOutset + spike))
            }
            path.closeSubpath()
        }
        path.addEllipse(in: face)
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
