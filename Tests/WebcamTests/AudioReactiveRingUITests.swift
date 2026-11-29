import AppKit
import AVFoundation
import XCTest
@testable import Horus

@MainActor
final class AudioReactiveRingUITests: XCTestCase {
    func testVoiceTickOnlyChangesRingPathOutsideTheCameraMask() {
        let view = CameraPlacementCanvas.CanvasView(frame: CGRect(x: 0, y: 0, width: 480, height: 270))
        view.configure(session: AVCaptureSession(), cameraState: .inactive,
            displayFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            panelSize: CGSize(width: 220, height: 220), anchor: CGPoint(x: 0.5, y: 0.5),
            canMove: true, onMove: { _ in }, onActivate: {})
        let face = view.bubbleFrame
        let mask = view.contentMask.path
        let border = view.bubbleBorder.path
        let shadow = view.bubbleLayer.shadowPath
        let preview = view.previewLayer.frame
        let quiet = view.ringLayer.path
        view.needsDisplay = false

        view.ringLayer.update(frame: CameraEffectFrame(level: 0.9, hostTime: 12.5))

        XCTAssertNotEqual(view.ringLayer.path, quiet)
        XCTAssertTrue(view.ringLayer.superlayer === view.layer)
        XCTAssertTrue(view.contentLayer.mask === view.contentMask)
        XCTAssertNil(view.ringLayer.mask)
        XCTAssertNil(view.ringLayer.fillColor)
        XCTAssertEqual(view.ringLayer.strokeColor, NSColor.black.cgColor)
        XCTAssertEqual(view.ringLayer.lineCap, .round)
        XCTAssertEqual(view.bubbleFrame, face)
        XCTAssertEqual(view.contentMask.path, mask)
        XCTAssertEqual(view.bubbleBorder.path, border)
        XCTAssertEqual(view.bubbleLayer.shadowPath, shadow)
        XCTAssertEqual(view.previewLayer.frame, preview)
        XCTAssertFalse(view.needsDisplay)
        XCTAssertTrue(view.ringLayer.animationKeys()?.isEmpty ?? true)
        XCTAssertEqual(view.ringLayer.lineWidth, 0.82 * face.width / 220, accuracy: 0.000_001)
        view.dismantle()
    }

    func testCameraOffHidesTheEntireRing() {
        let view = CameraPlacementCanvas.CanvasView(frame: CGRect(x: 0, y: 0, width: 480, height: 270))
        view.configure(session: AVCaptureSession(), cameraState: .disabled,
            displayFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            panelSize: CGSize(width: 220, height: 220), anchor: CGPoint(x: 1, y: 0),
            canMove: true, onMove: { _ in }, onActivate: {})
        XCTAssertTrue(view.ringLayer.isHidden)
        XCTAssertTrue(view.bubbleLayer.isHidden)
        XCTAssertNil(view.previewLayer.session)
        view.dismantle()
    }

    func testFloatingPreviewKeeps220PointFaceAndDetachesOnHide() {
        let session = AVCaptureSession()
        let view = FloatingCameraView(frame: CGRect(x: 0, y: 0, width: 264, height: 264))
        view.configure(session: session, effectState: CameraEffectState())
        view.layout()
        XCTAssertEqual(view.contentLayer.frame, CGRect(x: 22, y: 22, width: 220, height: 220))
        XCTAssertEqual(view.ringLayer.frame, view.bounds)
        XCTAssertTrue(view.ringLayer.superlayer === view.contentLayer.superlayer)
        XCTAssertTrue(view.contentLayer.mask === view.contentMask)
        XCTAssertEqual(view.contentMask.path,
            CGPath(ellipseIn: CGRect(x: 0, y: 0, width: 220, height: 220), transform: nil))
        XCTAssertTrue(view.previewLayer.session === session)
        XCTAssertFalse(session.isRunning)
        view.suspend()
        XCTAssertNil(view.previewLayer.session)
        view.dismantle()
    }

    func testExpandedPanelOnlyHitsTheOriginalCircularFace() {
        let parent = NSView(frame: CGRect(x: 0, y: 0, width: 600, height: 500))
        let view = CameraDragView(frame: CGRect(x: 37, y: 19, width: 264, height: 264))
        parent.addSubview(view)
        XCTAssertEqual(view.faceFrame, CGRect(x: 22, y: 22, width: 220, height: 220))
        XCTAssertTrue(view.hitTest(CGPoint(x: 37 + 132, y: 19 + 132)) === view)
        XCTAssertNil(view.hitTest(CGPoint(x: 37 + 10, y: 19 + 132)))
        XCTAssertNil(view.hitTest(CGPoint(x: 37 + 23, y: 19 + 23)))
        XCTAssertFalse(view.mouseDownCanMoveWindow)
        view.dismantle()
    }

    func testExpandedPanelClampsItsFaceAt24PointDisplayInset() {
        let display = CGRect(x: -1920, y: -200, width: 1920, height: 1080)
        for origin in [CGPoint(x: -5000, y: -4000), CGPoint(x: 5000, y: 4000)] {
            let face = CGRect(origin: origin, size: CGSize(width: 220, height: 220))
            let panel = AudioReactiveRingGeometry.outerFrame(for: face)
            let result = CameraDragView.clampedPanelFrame(panel, within: display)
            let expected = OverlayGeometry.clampedFrame(face, within: display, inset: 24)
            XCTAssertEqual(AudioReactiveRingGeometry.faceFrame(for: result), expected)
            XCTAssertEqual(result.size, CGSize(width: 264, height: 264))
            XCTAssertTrue(display.contains(result))
        }
    }

    func testDetachedPreviewDoesNotStartPolling() {
        let view = NSView(frame: CGRect(x: 0, y: 0, width: 264, height: 264))
        let ring = AudioReactiveRingLayer()
        ring.configure(around: CGRect(x: 22, y: 22, width: 220, height: 220), contentsScale: 2)
        let animator = CameraRingAnimator(view: view, ringLayer: ring)
        let state = CameraEffectState()
        state.publish(CameraEffectFrame(level: 0.8, hostTime: 2))
        animator.configure(effectState: state, enabled: true)
        animator.windowDidChange()
        XCTAssertFalse(animator.isPolling)
        animator.dismantle()
        XCTAssertFalse(animator.isPolling)
    }
}
