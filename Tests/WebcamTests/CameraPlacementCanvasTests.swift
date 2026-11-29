import AppKit
import AVFoundation
import XCTest
@testable import Horus

@MainActor
final class CameraPlacementCanvasTests: XCTestCase {
    private let display = CGRect(x: -1920, y: -200, width: 1920, height: 1080)
    private let panelSize = CGSize(width: 220, height: 220)

    func testNativeGeometryAndCircularHitRegionFollowAnOffsetCanvas() {
        let parent = NSView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        let view = CameraPlacementCanvas.CanvasView(frame: CGRect(x: 37, y: 22, width: 480, height: 270))
        parent.addSubview(view)
        configure(view, anchor: CGPoint(x: 0.8, y: 0.2))

        assertRect(view.bubbleFrame, equals: CGRect(x: 334, y: 49, width: 55, height: 55))
        let centerInParent = CGPoint(x: view.frame.minX + view.bubbleFrame.midX,
                                     y: view.frame.minY + view.bubbleFrame.midY)
        XCTAssertTrue(view.hitTest(centerInParent) === view)
        let cornerInParent = CGPoint(x: view.frame.minX + view.bubbleFrame.minX + 1,
                                     y: view.frame.minY + view.bubbleFrame.minY + 1)
        XCTAssertNil(view.hitTest(cornerInParent))
        XCTAssertNil(view.hitTest(CGPoint(x: view.frame.minX + 1, y: view.frame.minY + 1)))
        XCTAssertTrue(view.acceptsFirstMouse(for: nil))
        XCTAssertFalse(view.mouseDownCanMoveWindow)
        XCTAssertEqual(view.accessibilityLabel(), "Enable camera. Drag to position.")
        view.dismantle()
    }

    func testHorizontalDragReversesWithoutJumpingOrActivatingCamera() {
        let view = makeView()
        var moves: [CGPoint] = []
        var activations = 0
        configure(view, anchor: CGPoint(x: 0.5, y: 0.5),
                  onMove: { moves.append($0) }, onActivate: { activations += 1 })
        let initialFrame = view.bubbleFrame
        let start = center(initialFrame)
        view.needsDisplay = false
        view.mouseDown(with: event(.leftMouseDown, at: start))
        view.mouseDragged(with: event(.leftMouseDragged, at: start.applyingOffset(x: 90)))
        XCTAssertEqual(view.bubbleFrame.minX, initialFrame.minX + 90, accuracy: 0.000_001)
        XCTAssertEqual(view.bubbleFrame.minY, initialFrame.minY, accuracy: 0.000_001)
        XCTAssertTrue(view.layer?.needsDisplay() == true)

        view.mouseDragged(with: event(.leftMouseDragged, at: start.applyingOffset(x: -70)))
        XCTAssertEqual(view.bubbleFrame.minX, initialFrame.minX - 70, accuracy: 0.000_001)
        view.mouseDragged(with: event(.leftMouseDragged, at: start))
        assertRect(view.bubbleFrame, equals: initialFrame)
        view.mouseUp(with: event(.leftMouseUp, at: start))
        XCTAssertEqual(moves.count, 3)
        XCTAssertEqual(moves.last?.x ?? -1, 0.5, accuracy: 0.000_001)
        XCTAssertEqual(activations, 0)
        XCTAssertTrue(view.bubbleLayer.animationKeys()?.isEmpty ?? true)
        view.dismantle()
    }

    func testHorizontalDragClampsAtBothEdgesAndCanReturnFromBoundary() {
        let view = makeView()
        configure(view, anchor: CGPoint(x: 0.5, y: 0.5))
        let original = view.bubbleFrame
        let start = center(original)
        view.mouseDown(with: event(.leftMouseDown, at: start))
        view.mouseDragged(with: event(.leftMouseDragged, at: start.applyingOffset(x: -2000)))
        XCTAssertEqual(view.bubbleFrame.minX, 10, accuracy: 0.000_001)
        view.mouseDragged(with: event(.leftMouseDragged, at: start.applyingOffset(x: 2000)))
        XCTAssertEqual(view.bubbleFrame.maxX, view.bounds.maxX - 10, accuracy: 0.000_001)
        view.mouseDragged(with: event(.leftMouseDragged, at: start))
        assertRect(view.bubbleFrame, equals: original)
        view.mouseUp(with: event(.leftMouseUp, at: start))
        view.dismantle()
    }

    func testClickActivatesOnlyInactiveCameraAndIgnoresSubthresholdMovement() {
        let view = makeView()
        var activations = 0
        var moves = 0
        let session = AVCaptureSession()
        for state in [CameraPlacementCanvas.CameraState.inactive, .starting, .running] {
            configure(view, session: session, state: state, onMove: { _ in moves += 1 },
                      onActivate: { activations += 1 })
            let start = center(view.bubbleFrame)
            view.mouseDown(with: event(.leftMouseDown, at: start))
            view.mouseDragged(with: event(.leftMouseDragged, at: start.applyingOffset(x: 2)))
            view.mouseUp(with: event(.leftMouseUp, at: start.applyingOffset(x: 2)))
        }
        XCTAssertEqual(activations, 1)
        XCTAssertEqual(moves, 0)
        XCTAssertFalse(session.isRunning)
        view.dismantle()
    }

    func testClickOutsideCircleOrReleasePastThresholdCannotActivate() {
        let view = makeView()
        var activations = 0
        configure(view, onActivate: { activations += 1 })
        let corner = view.bubbleFrame.origin.applyingOffset(x: 1, y: 1)
        view.mouseDown(with: event(.leftMouseDown, at: corner))
        view.mouseUp(with: event(.leftMouseUp, at: corner))
        let start = center(view.bubbleFrame)
        view.mouseDown(with: event(.leftMouseDown, at: start))
        view.mouseUp(with: event(.leftMouseUp, at: start.applyingOffset(x: 8)))
        XCTAssertEqual(activations, 0)
        view.dismantle()
    }

    func testAccessibilityPressActivatesOnlyInactiveCamera() {
        let view = makeView()
        var activations = 0
        for state in [CameraPlacementCanvas.CameraState.inactive, .starting, .running] {
            configure(view, state: state, onActivate: { activations += 1 })
            XCTAssertEqual(view.accessibilityPerformPress(), state == .inactive)
            XCTAssertEqual(view.accessibilityCustomActions()?.first?.name, "Enable camera")
        }
        XCTAssertEqual(activations, 1)
        view.dismantle()
        XCTAssertFalse(view.accessibilityPerformPress())
    }

    func testDisablingMovementCancelsAnActiveDragUntilMouseUp() {
        let view = makeView()
        var moves = 0
        var activations = 0
        let onMove: (CGPoint) -> Void = { _ in moves += 1 }
        let onActivate = { activations += 1 }
        configure(view, anchor: CGPoint(x: 0.5, y: 0.5), onMove: onMove, onActivate: onActivate)
        let start = center(view.bubbleFrame)
        view.mouseDown(with: event(.leftMouseDown, at: start))
        view.mouseDragged(with: event(.leftMouseDragged, at: start.applyingOffset(x: 20)))
        let movedFrame = view.bubbleFrame
        let movedAnchor = CameraPlacementGeometry.anchor(for: movedFrame, within: view.bounds, outerInset: 0.25)
        configure(view, anchor: movedAnchor, canMove: false, onMove: onMove, onActivate: onActivate)
        view.mouseDragged(with: event(.leftMouseDragged, at: start.applyingOffset(x: 60)))
        assertRect(view.bubbleFrame, equals: movedFrame)
        configure(view, anchor: movedAnchor, canMove: true, onMove: onMove, onActivate: onActivate)
        view.mouseDragged(with: event(.leftMouseDragged, at: start.applyingOffset(x: 80)))
        view.mouseUp(with: event(.leftMouseUp, at: start))
        XCTAssertEqual(moves, 1)
        XCTAssertEqual(activations, 0)
        assertRect(view.bubbleFrame, equals: movedFrame)
        view.dismantle()
    }

    func testMaskAndShadowStayEllipticalAfterResizeAndStateChanges() {
        let view = makeView()
        let session = AVCaptureSession()
        configure(view, session: session)
        let contentIdentity = view.contentLayer
        let maskIdentity = view.contentMask
        view.frame.size = CGSize(width: 640, height: 360)
        view.layout()
        configure(view, session: session, state: .running, anchor: CGPoint(x: 0.2, y: 0.8))
        let local = CGRect(origin: .zero, size: view.bubbleFrame.size)
        let ellipse = CGPath(ellipseIn: local, transform: nil)
        XCTAssertTrue(view.contentLayer === contentIdentity)
        XCTAssertTrue(view.contentMask === maskIdentity)
        XCTAssertTrue(view.contentLayer.mask === view.contentMask)
        XCTAssertEqual(view.contentMask.path, ellipse)
        XCTAssertEqual(view.bubbleLayer.shadowPath, ellipse)
        XCTAssertEqual(view.bubbleBorder.path,
                       CGPath(ellipseIn: local.insetBy(dx: 1, dy: 1), transform: nil))
        XCTAssertNil(view.bubbleLayer.mask)
        XCTAssertFalse(view.bubbleLayer.masksToBounds)
        XCTAssertTrue(view.layer?.masksToBounds == true)
        XCTAssertEqual(view.bubbleLayer.shadowOffset, CGSize(width: 0, height: -3))
        XCTAssertEqual(view.accessibilityLabel(), "Camera preview. Drag to move.")
        XCTAssertTrue(view.previewLayer.session === session)
        XCTAssertFalse(session.isRunning)
        view.dismantle()
    }

    func testDismantlingOneCanvasDoesNotDetachAnotherSharedSessionPreview() {
        let session = AVCaptureSession()
        let first = makeView()
        let second = makeView()
        configure(first, session: session, state: .running)
        configure(second, session: session, state: .running)
        first.dismantle()
        XCTAssertNil(first.previewLayer.session)
        XCTAssertTrue(second.previewLayer.session === session)
        XCTAssertFalse(session.isRunning)
        second.dismantle()
    }

    func testDisabledCameraHasNoBubbleConnectionOrInteractiveTarget() {
        let view = makeView()
        let session = AVCaptureSession()
        var activations = 0
        var moves = 0
        configure(view, session: session, state: .running)
        configure(view, session: session, state: .disabled,
                  onMove: { _ in moves += 1 }, onActivate: { activations += 1 })
        let start = center(view.bubbleFrame)
        XCTAssertTrue(view.bubbleLayer.isHidden)
        XCTAssertNil(view.previewLayer.session)
        XCTAssertFalse(view.isAccessibilityElement())
        XCTAssertFalse(view.accessibilityPerformPress())
        XCTAssertNil(view.hitTest(start))
        view.mouseDown(with: event(.leftMouseDown, at: start))
        view.mouseDragged(with: event(.leftMouseDragged, at: start.applyingOffset(x: 50)))
        view.mouseUp(with: event(.leftMouseUp, at: start))
        XCTAssertEqual(moves, 0)
        XCTAssertEqual(activations, 0)
        XCTAssertFalse(session.isRunning)
        configure(view, session: session, state: .inactive)
        XCTAssertFalse(view.bubbleLayer.isHidden)
        XCTAssertTrue(view.isAccessibilityElement())
        XCTAssertTrue(view.hitTest(center(view.bubbleFrame)) === view)
        view.dismantle()
    }

    func testCameraOffCancelsAnExistingDragEvenAfterReenabling() {
        let view = makeView()
        var moves = 0
        var activations = 0
        let onMove: (CGPoint) -> Void = { _ in moves += 1 }
        let onActivate = { activations += 1 }
        configure(view, anchor: CGPoint(x: 0.5, y: 0.5), onMove: onMove, onActivate: onActivate)
        let start = center(view.bubbleFrame)
        view.mouseDown(with: event(.leftMouseDown, at: start))
        view.mouseDragged(with: event(.leftMouseDragged, at: start.applyingOffset(x: 20)))
        let anchor = CameraPlacementGeometry.anchor(for: view.bubbleFrame, within: view.bounds, outerInset: 0.25)
        configure(view, state: .disabled, anchor: anchor, onMove: onMove, onActivate: onActivate)
        configure(view, state: .inactive, anchor: anchor, onMove: onMove, onActivate: onActivate)
        view.mouseDragged(with: event(.leftMouseDragged, at: start.applyingOffset(x: 80)))
        view.mouseUp(with: event(.leftMouseUp, at: start))
        XCTAssertEqual(moves, 1)
        XCTAssertEqual(activations, 0)
        view.dismantle()
    }

    func testCanvasMatchesTheDesktopFaceAndOuterArtworkAtCornersAndOnTinyDisplays() {
        for display in [self.display,
                        CGRect(x: -79, y: -60, width: 79, height: 60),
                        CGRect(x: 10, y: -300, width: 60, height: 300)] {
            let scale: CGFloat = display.width > 100 ? 0.25 : 2
            let view = CameraPlacementCanvas.CanvasView(frame:
                CGRect(x: 0, y: 0, width: display.width * scale, height: display.height * scale))
            for anchor in [CGPoint.zero, CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1),
                           CGPoint(x: 1, y: 1), CGPoint(x: 0.23, y: 0.67)] {
                view.configure(session: AVCaptureSession(), cameraState: .inactive,
                    displayFrame: display, panelSize: panelSize, anchor: anchor,
                    canMove: true, onMove: { _ in }, onActivate: {})
                let desktopFace = CameraPlacementGeometry.frame(size: panelSize, anchor: anchor, within: display)
                let expected = CGRect(x: (desktopFace.minX - display.minX) * scale,
                                      y: (desktopFace.minY - display.minY) * scale,
                                      width: desktopFace.width * scale, height: desktopFace.height * scale)
                assertRect(view.bubbleFrame, equals: expected)
                let outer = AudioReactiveRingGeometry.outerFrame(for: view.bubbleFrame)
                let available = view.bounds.insetBy(dx: scale, dy: scale)
                XCTAssertTrue(available.insetBy(dx: -0.000_001, dy: -0.000_001).contains(outer))
            }
            view.dismantle()
        }
    }

    private func makeView() -> CameraPlacementCanvas.CanvasView {
        CameraPlacementCanvas.CanvasView(frame: CGRect(x: 0, y: 0, width: 480, height: 270))
    }

    private func configure(_ view: CameraPlacementCanvas.CanvasView,
                           session: AVCaptureSession = AVCaptureSession(),
                           state: CameraPlacementCanvas.CameraState = .inactive,
                           anchor: CGPoint = CGPoint(x: 1, y: 0), canMove: Bool = true,
                           onMove: @escaping (CGPoint) -> Void = { _ in },
                           onActivate: @escaping () -> Void = {}) {
        view.configure(session: session, cameraState: state, displayFrame: display,
                       panelSize: panelSize, anchor: anchor, canMove: canMove,
                       onMove: onMove, onActivate: onActivate)
    }

    private func event(_ type: NSEvent.EventType, at point: CGPoint) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                          windowNumber: 0, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
    }

    private func center(_ rect: CGRect) -> CGPoint { CGPoint(x: rect.midX, y: rect.midY) }

    private func assertRect(_ actual: CGRect, equals expected: CGRect,
                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.minX, expected.minX, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(actual.minY, expected.minY, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(actual.width, expected.width, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(actual.height, expected.height, accuracy: 0.000_001, file: file, line: line)
    }
}

private extension CGPoint {
    func applyingOffset(x: CGFloat = 0, y: CGFloat = 0) -> CGPoint { CGPoint(x: self.x + x, y: self.y + y) }
}
