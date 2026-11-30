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

        assertRect(view.bubbleFrame, equals: CGRect(x: 333.1, y: 49.9, width: 55, height: 55))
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
        XCTAssertEqual(view.bubbleFrame.minX, 11.5, accuracy: 0.000_001)
        view.mouseDragged(with: event(.leftMouseDragged, at: start.applyingOffset(x: 2000)))
        XCTAssertEqual(view.bubbleFrame.maxX, view.bounds.maxX - 11.5, accuracy: 0.000_001)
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

    func testInvisibleEdgeBandResizesAndAnInnerDragKeepsMovingAcrossTheBorder() {
        let view = makeView()
        var moves = 0
        var resizes: [CGRect] = []
        configure(view, anchor: CGPoint(x: 0.5, y: 0.5), onMove: { _ in moves += 1 },
                  onResize: { resizes.append($0) })
        let original = view.bubbleFrame
        let edge = CGPoint(x: original.maxX - 1, y: original.midY)
        let justOutside = CGPoint(x: original.maxX + 2, y: original.midY)
        XCTAssertTrue(view.hitTest(justOutside) === view)
        XCTAssertNil(view.hitTest(CGPoint(x: original.maxX + 4, y: original.midY)))
        view.mouseDown(with: event(.leftMouseDown, at: edge))
        view.mouseDragged(with: event(.leftMouseDragged, at: edge.applyingOffset(x: 8)))
        XCTAssertEqual(resizes.count, 1)
        XCTAssertEqual(resizes.first?.width ?? 0, 284, accuracy: 0.000_001)
        XCTAssertEqual(view.bubbleFrame.width, 71, accuracy: 0.000_001)
        XCTAssertEqual(view.bubbleFrame.midX, original.midX, accuracy: 0.000_001)
        XCTAssertEqual(view.bubbleFrame.midY, original.midY, accuracy: 0.000_001)
        XCTAssertEqual(moves, 0)
        view.mouseUp(with: event(.leftMouseUp, at: edge.applyingOffset(x: 8)))

        let resized = view.bubbleFrame
        let inner = CGPoint(x: resized.maxX - 4, y: resized.midY)
        view.mouseDown(with: event(.leftMouseDown, at: inner))
        view.mouseDragged(with: event(.leftMouseDragged, at: inner.applyingOffset(x: 30)))
        XCTAssertEqual(moves, 1)
        XCTAssertEqual(resizes.count, 1)
        XCTAssertEqual(view.bubbleFrame.width, resized.width, accuracy: 0.000_001)
        XCTAssertEqual(view.bubbleFrame.minX, resized.minX + 30, accuracy: 0.000_001)
        view.mouseUp(with: event(.leftMouseUp, at: inner.applyingOffset(x: 30)))
        view.dismantle()
    }

    func testBorderClickNeverActivatesAndResizeModeStaysLatchedInsideCircle() {
        let view = makeView()
        var activations = 0
        var moves = 0
        var resizes: [CGRect] = []
        configure(view, anchor: CGPoint(x: 0.5, y: 0.5), onMove: { _ in moves += 1 },
                  onActivate: { activations += 1 }, onResize: { resizes.append($0) })
        let edge = CGPoint(x: view.bubbleFrame.maxX, y: view.bubbleFrame.midY)
        view.mouseDown(with: event(.leftMouseDown, at: edge))
        view.mouseUp(with: event(.leftMouseUp, at: edge))
        XCTAssertEqual(activations, 0)
        view.mouseDown(with: event(.leftMouseDown, at: edge))
        view.mouseDragged(with: event(.leftMouseDragged, at: edge.applyingOffset(x: -6)))
        XCTAssertEqual(resizes.last?.width ?? 0, 172, accuracy: 0.000_001)
        XCTAssertEqual(moves, 0)
        view.mouseUp(with: event(.leftMouseUp, at: edge.applyingOffset(x: -6)))
        XCTAssertEqual(activations, 0)
        let inner = center(view.bubbleFrame)
        view.mouseDown(with: event(.leftMouseDown, at: inner))
        view.mouseUp(with: event(.leftMouseUp, at: inner))
        XCTAssertEqual(activations, 1)
        view.dismantle()
    }

    func testResizeLimitsAndDirectionReversalUseTheInitialFace() {
        let view = makeView()
        var resizes: [CGRect] = []
        configure(view, anchor: CGPoint(x: 0.5, y: 0.5), onResize: { resizes.append($0) })
        let original = view.bubbleFrame
        let edge = CGPoint(x: original.maxX, y: original.midY)
        view.mouseDown(with: event(.leftMouseDown, at: edge))
        view.mouseDragged(with: event(.leftMouseDragged, at: edge.applyingOffset(x: 1000)))
        XCTAssertEqual(resizes.last?.width ?? 0, 360, accuracy: 0.000_001)
        view.mouseDragged(with: event(.leftMouseDragged, at: edge.applyingOffset(x: -1000)))
        XCTAssertEqual(resizes.last?.width ?? 0, 150, accuracy: 0.000_001)
        view.mouseDragged(with: event(.leftMouseDragged, at: edge))
        XCTAssertEqual(resizes.last?.width ?? 0, 220, accuracy: 0.000_001)
        assertRect(view.bubbleFrame, equals: original)
        view.mouseUp(with: event(.leftMouseUp, at: edge))
        assertRect(view.bubbleFrame, equals: original)
        XCTAssertTrue(view.bubbleLayer.animationKeys()?.isEmpty ?? true)
        view.dismantle()
    }

    func testResizeCallbackUsesGlobalDisplayCoordinatesWithOffsetViewAndBounds() {
        let parent = NSView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        let view = CameraPlacementCanvas.CanvasView(frame: CGRect(x: 37, y: 22, width: 480, height: 270))
        parent.addSubview(view)
        view.bounds.origin = CGPoint(x: 13, y: -17)
        let session = AVCaptureSession()
        let anchor = CGPoint(x: 0.35, y: 0.45)
        var resizes: [CGRect] = []
        configure(view, session: session, anchor: anchor, onResize: { resizes.append($0) })
        let original = CameraPlacementGeometry.frame(size: panelSize, anchor: anchor, within: display)
        let radius = view.bubbleFrame.width / 2
        let edge = CGPoint(x: view.bubbleFrame.midX + radius / sqrt(2),
                           y: view.bubbleFrame.midY + radius / sqrt(2))
        let end = edge.applyingOffset(x: 4.25, y: 3.75)
        view.mouseDown(with: event(.leftMouseDown, at: view.convert(edge, to: nil)))
        view.mouseDragged(with: event(.leftMouseDragged, at: view.convert(end, to: nil)))
        let expectedDiameter: CGFloat = 220 + 2 * (17 + 15) / sqrt(2)
        let expected = CGRect(x: original.midX - expectedDiameter / 2,
                              y: original.midY - expectedDiameter / 2,
                              width: expectedDiameter, height: expectedDiameter)
        XCTAssertEqual(resizes.count, 1)
        if let resized = resizes.first { assertRect(resized, equals: expected) }
        XCTAssertEqual(view.bubbleFrame.minX, view.bounds.minX + (expected.minX - display.minX) / 4,
                       accuracy: 0.000_001)
        XCTAssertEqual(view.bubbleFrame.minY, view.bounds.minY + (expected.minY - display.minY) / 4,
                       accuracy: 0.000_001)
        view.mouseUp(with: event(.leftMouseUp, at: view.convert(end, to: nil)))
        XCTAssertFalse(session.isRunning)
        XCTAssertTrue(session.inputs.isEmpty)
        view.dismantle()
    }

    func testOwnConfigureUpdatesAndStaleEchoKeepAnActiveResizeStable() {
        let view = makeView()
        let session = AVCaptureSession()
        let anchor = CGPoint(x: 0.5, y: 0.5)
        var resizes: [CGRect] = []
        let onResize: (CGRect) -> Void = { resizes.append($0) }
        configure(view, session: session, anchor: anchor, onResize: onResize)
        let original = view.bubbleFrame
        let edge = CGPoint(x: original.maxX, y: original.midY)
        view.mouseDown(with: event(.leftMouseDown, at: edge))
        view.mouseDragged(with: event(.leftMouseDragged, at: edge.applyingOffset(x: 8)))
        let first = resizes.last!
        let firstAnchor = CameraPlacementGeometry.anchor(for: first, within: display)
        configure(view, session: session, anchor: firstAnchor, size: first.size, onResize: onResize)
        view.layout()
        view.mouseDragged(with: event(.leftMouseDragged, at: edge.applyingOffset(x: 12)))
        XCTAssertEqual(resizes.count, 2)
        XCTAssertEqual(resizes.last?.width ?? 0, 316, accuracy: 0.000_001)
        let resized = view.bubbleFrame
        // SwiftUI can deliver an older model value while a newer drag event is already drawn.
        configure(view, session: session, anchor: firstAnchor, size: first.size, onResize: onResize)
        assertRect(view.bubbleFrame, equals: resized)
        view.mouseUp(with: event(.leftMouseUp, at: edge.applyingOffset(x: 12)))
        assertRect(view.bubbleFrame, equals: resized)
        view.mouseDown(with: event(.leftMouseDown,
                                  at: CGPoint(x: resized.maxX, y: resized.midY)))
        view.mouseDragged(with: event(.leftMouseDragged,
                                     at: CGPoint(x: resized.maxX - 4, y: resized.midY)))
        XCTAssertEqual(resizes.last?.width ?? 0, 284, accuracy: 0.000_001)
        view.mouseUp(with: event(.leftMouseUp,
                                at: CGPoint(x: resized.maxX - 4, y: resized.midY)))
        XCTAssertFalse(session.isRunning)
        view.dismantle()
    }

    func testResizeCancellationStaysLatchedUntilMouseUp() {
        enum Cancellation {
            case cameraOff, movementDisabled, displayChanged, layoutChanged, boundsOriginChanged
            case hidden, detached, dismantled
        }
        for cancellation in [Cancellation.cameraOff, .movementDisabled, .displayChanged, .layoutChanged,
                             .boundsOriginChanged, .hidden, .detached, .dismantled] {
            let view = makeView()
            var resizes: [CGRect] = []
            var activations = 0
            let onResize: (CGRect) -> Void = { resizes.append($0) }
            let onActivate = { activations += 1 }
            configure(view, anchor: CGPoint(x: 0.5, y: 0.5), onActivate: onActivate, onResize: onResize)
            let edge = CGPoint(x: view.bubbleFrame.maxX, y: view.bubbleFrame.midY)
            view.mouseDown(with: event(.leftMouseDown, at: edge))
            view.mouseDragged(with: event(.leftMouseDragged, at: edge.applyingOffset(x: 4)))
            let face = resizes.last!
            let anchor = CameraPlacementGeometry.anchor(for: face, within: display)
            switch cancellation {
            case .cameraOff:
                configure(view, state: .disabled, anchor: anchor, size: face.size, onResize: onResize)
            case .movementDisabled:
                configure(view, anchor: anchor, canMove: false, size: face.size, onResize: onResize)
            case .displayChanged:
                view.configure(session: AVCaptureSession(), cameraState: .inactive,
                    displayFrame: display.offsetBy(dx: 20, dy: 30), panelSize: face.size, anchor: anchor,
                    canMove: true, onMove: { _ in }, onActivate: onActivate, onResize: onResize)
            case .layoutChanged:
                view.frame.size = CGSize(width: 640, height: 360)
                view.layout()
            case .boundsOriginChanged:
                view.bounds.origin = CGPoint(x: 13, y: -17)
                view.layout()
            case .hidden:
                view.viewDidHide()
            case .detached:
                view.viewDidMoveToWindow()
            case .dismantled:
                view.dismantle()
            }
            configure(view, anchor: anchor, size: face.size, onActivate: onActivate, onResize: onResize)
            view.mouseDragged(with: event(.leftMouseDragged, at: edge.applyingOffset(x: 8)))
            view.mouseUp(with: event(.leftMouseUp, at: edge))
            XCTAssertEqual(resizes.count, 1, "Cancellation: \(cancellation)")
            XCTAssertEqual(activations, 0)
            let newEdge = CGPoint(x: view.bubbleFrame.maxX, y: view.bubbleFrame.midY)
            view.mouseDown(with: event(.leftMouseDown, at: view.convert(newEdge, to: nil)))
            view.mouseDragged(with: event(.leftMouseDragged,
                                         at: view.convert(newEdge.applyingOffset(x: 4), to: nil)))
            view.mouseUp(with: event(.leftMouseUp,
                                    at: view.convert(newEdge.applyingOffset(x: 4), to: nil)))
            XCTAssertEqual(resizes.count, 2, "Cancellation: \(cancellation)")
            view.dismantle()
        }
    }

    func testAccessibilitySizeActionsUseResizeCallbackWithoutActivatingOrStartingCapture() {
        let view = makeView()
        let session = AVCaptureSession()
        var resizes: [CGRect] = []
        var activations = 0
        configure(view, session: session, anchor: CGPoint(x: 0.5, y: 0.5),
                  onActivate: { activations += 1 }, onResize: { resizes.append($0) })
        XCTAssertEqual(view.accessibilityCustomActions()?.map(\.name),
                       ["Enable camera", "Increase camera size", "Decrease camera size"])
        XCTAssertTrue(view.accessibilityPerformIncrement())
        XCTAssertEqual(resizes.last?.width ?? 0, 240, accuracy: 0.000_001)
        XCTAssertTrue(view.accessibilityPerformDecrement())
        XCTAssertEqual(resizes.last?.width ?? 0, 220, accuracy: 0.000_001)
        XCTAssertEqual(activations, 0)
        XCTAssertFalse(session.isRunning)
        configure(view, session: session, canMove: false, onResize: { resizes.append($0) })
        XCTAssertFalse(view.accessibilityPerformIncrement())
        configure(view, session: session, state: .disabled, onResize: { resizes.append($0) })
        XCTAssertFalse(view.accessibilityPerformDecrement())
        view.dismantle()
        XCTAssertFalse(view.accessibilityPerformIncrement())
    }

    func testPositioningPlaceholderCanMoveAndResizeWithoutAttachingOrActivatingCamera() {
        let view = makeView()
        let session = AVCaptureSession()
        var resizes: [CGRect] = []
        var moves = 0
        var activations = 0
        configure(view, session: session, state: .positioning, anchor: CGPoint(x: 0.5, y: 0.5),
            onMove: { _ in moves += 1 }, onActivate: { activations += 1 },
            onResize: { resizes.append($0) })
        XCTAssertNil(view.previewLayer.session)
        XCTAssertTrue(view.previewLayer.isHidden)
        XCTAssertFalse(view.bubbleLayer.isHidden)
        XCTAssertEqual(view.accessibilityRole(), .image)
        XCTAssertEqual(view.accessibilityLabel(), "Camera position. Drag inside to move. Drag the border to resize.")
        XCTAssertEqual(view.accessibilityCustomActions()?.map(\.name),
                       ["Increase camera size", "Decrease camera size"])
        XCTAssertFalse(view.accessibilityPerformPress())
        let edge = CGPoint(x: view.bubbleFrame.maxX, y: view.bubbleFrame.midY)
        view.mouseDown(with: event(.leftMouseDown, at: edge))
        view.mouseDragged(with: event(.leftMouseDragged, at: edge.applyingOffset(x: 10)))
        view.mouseUp(with: event(.leftMouseUp, at: edge.applyingOffset(x: 10)))
        XCTAssertEqual(resizes.last?.width ?? 0, 300, accuracy: 0.000_001)
        let start = center(view.bubbleFrame)
        view.mouseDown(with: event(.leftMouseDown, at: start))
        view.mouseDragged(with: event(.leftMouseDragged, at: start.applyingOffset(x: -20)))
        view.mouseUp(with: event(.leftMouseUp, at: start.applyingOffset(x: -20)))
        XCTAssertEqual(moves, 1)
        XCTAssertEqual(activations, 0)
        XCTAssertNil(view.previewLayer.session)
        XCTAssertFalse(session.isRunning)
        XCTAssertTrue(session.inputs.isEmpty)
        view.dismantle()
    }

    func testPositioningStateDetachesAnyPreviouslyAttachedPreviewSession() {
        let view = makeView()
        let session = AVCaptureSession()
        configure(view, session: session, state: .running)
        XCTAssertTrue(view.previewLayer.session === session)
        configure(view, session: session, state: .positioning)
        XCTAssertNil(view.previewLayer.session)
        XCTAssertTrue(view.previewLayer.isHidden)
        XCTAssertFalse(view.bubbleLayer.isHidden)
        XCTAssertFalse(session.isRunning)
        view.dismantle()
    }

    private func makeView() -> CameraPlacementCanvas.CanvasView {
        CameraPlacementCanvas.CanvasView(frame: CGRect(x: 0, y: 0, width: 480, height: 270))
    }

    private func configure(_ view: CameraPlacementCanvas.CanvasView,
                           session: AVCaptureSession = AVCaptureSession(),
                           state: CameraPlacementCanvas.CameraState = .inactive,
                           anchor: CGPoint = CGPoint(x: 1, y: 0), canMove: Bool = true,
                           size: CGSize? = nil,
                           onMove: @escaping (CGPoint) -> Void = { _ in },
                           onActivate: @escaping () -> Void = {},
                           onResize: ((CGRect) -> Void)? = nil) {
        view.configure(session: session, cameraState: state, displayFrame: display,
                       panelSize: size ?? panelSize, anchor: anchor, canMove: canMove,
                       onMove: onMove, onActivate: onActivate, onResize: onResize)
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
