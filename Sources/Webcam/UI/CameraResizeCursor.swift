import AppKit

/// Uses the system pointer for feedback without adding artwork to the camera.
enum CameraResizeCursor {
    static func cursor(at point: CGPoint, face: CGRect, edgeWidth: CGFloat = 5) -> NSCursor {
        switch CameraResizeGeometry.region(at: point, face: face, edgeWidth: edgeWidth) {
        case .move:
            return .openHand
        case .resize:
            let angle = atan2(point.y - face.midY, point.x - face.midX)
            let index = (Int((angle / (.pi / 4)).rounded()) + 8) % 8
            let positions: [NSCursor.FrameResizePosition] = [
                .right, .topRight, .top, .topLeft, .left, .bottomLeft, .bottom, .bottomRight
            ]
            return .frameResize(position: positions[index], directions: .all)
        case nil:
            return .arrow
        }
    }
}
