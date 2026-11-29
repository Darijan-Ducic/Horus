import CoreGraphics

/// Fits the complete camera artwork while exposing face bounds to placement clients.
enum CameraPlacementGeometry {
    static let defaultOuterInset: CGFloat = 1

    static func frame(size: CGSize, anchor: CGPoint, within displayFrame: CGRect,
                      outerInset: CGFloat = CameraPlacementGeometry.defaultOuterInset) -> CGRect {
        guard size.width.isFinite, size.height.isFinite,
              size.width > 0, size.height > 0 else { return .zero }
        let desiredFace = CGRect(origin: .zero, size: size)
        let desiredOuter = AudioReactiveRingGeometry.outerFrame(for: desiredFace)
        let outer = OverlayGeometry.frame(size: desiredOuter.size, anchor: anchor,
                                          within: displayFrame, inset: outerInset)
        return AudioReactiveRingGeometry.faceFrame(for: outer)
    }

    static func anchor(for faceFrame: CGRect, within displayFrame: CGRect,
                       outerInset: CGFloat = CameraPlacementGeometry.defaultOuterInset) -> CGPoint {
        let outer = AudioReactiveRingGeometry.outerFrame(for: faceFrame)
        return OverlayGeometry.anchor(for: outer, within: displayFrame, inset: outerInset)
    }
}
