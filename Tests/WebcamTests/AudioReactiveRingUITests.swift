import AppKit
import AVFoundation
import XCTest
@testable import Horus

@MainActor
final class AudioReactiveRingUITests: XCTestCase {
    func testSilentPollingReusesArtworkButVoiceAndGeometryStillUpdateIt() throws {
        let ring = AudioReactiveRingLayer()
        let face = CGRect(x: 45, y: 45, width: 220, height: 220)
        ring.configure(around: face, contentsScale: 2)
        ring.update(frame: CameraEffectFrame(level: 0, hostTime: 1))
        let quietPath = try XCTUnwrap(ring.path)
        let quietBuildCount = ring.pathBuildCountForTesting

        for time in [2.0, 3.0, 100.0] {
            ring.update(frame: CameraEffectFrame(level: 0, hostTime: time))
            XCTAssertTrue(ring.path === quietPath, "Silence must not rebuild the same 80 strokes every poll")
            XCTAssertEqual(ring.pathBuildCountForTesting, quietBuildCount)
        }
        ring.update(frame: CameraEffectFrame(level: 0.5, hostTime: 101))
        let speakingPath = try XCTUnwrap(ring.path)
        XCTAssertNotEqual(speakingPath, quietPath)
        ring.update(frame: CameraEffectFrame(level: 0.5, hostTime: 102))
        XCTAssertNotEqual(ring.path, speakingPath, "Speaking must still animate with time")
        ring.update(frame: CameraEffectFrame(level: 0, hostTime: 103))
        XCTAssertEqual(ring.path, quietPath)

        ring.configure(around: CGRect(x: 60, y: 60, width: 300, height: 300), contentsScale: 2)
        let resized = try XCTUnwrap(ring.path)
        XCTAssertNotEqual(resized, quietPath)
        ring.update(frame: CameraEffectFrame(level: 0, hostTime: 104))
        XCTAssertTrue(ring.path === resized)
        ring.update(frame: .hidden)
        XCTAssertTrue(ring.isHidden)
        XCTAssertNil(ring.path)
        ring.update(frame: CameraEffectFrame(level: 0, hostTime: 105))
        XCTAssertFalse(ring.isHidden)
        XCTAssertEqual(ring.path, resized)
    }

    func testMicrophoneVisibilityRestoresQuietWhiteTicksAfterQuietAndLoudFrames() {
        let ring = AudioReactiveRingLayer()
        ring.configure(around: CGRect(x: 45, y: 45, width: 220, height: 220), contentsScale: 2)
        let outerFrame = ring.frame
        let strokeWidth = ring.lineWidth
        XCTAssertTrue(ring.isHidden)
        XCTAssertNil(ring.path)
        XCTAssertEqual(ring.strokeColor, NSColor.white.cgColor)

        ring.update(frame: .quiet)
        let quietPath = ring.path
        XCTAssertFalse(ring.isHidden)
        XCTAssertNotNil(quietPath)

        // These frames differ only in visibility: muted silence must disappear too.
        ring.update(frame: .hidden)
        XCTAssertTrue(ring.isHidden)
        XCTAssertNil(ring.path)
        ring.update(frame: .quiet)
        XCTAssertFalse(ring.isHidden)
        XCTAssertEqual(ring.path, quietPath)

        ring.update(frame: CameraEffectFrame(level: 0.9, hostTime: 12.5))
        XCTAssertFalse(ring.isHidden)
        XCTAssertNotEqual(ring.path, quietPath)
        ring.update(frame: .hidden)
        XCTAssertTrue(ring.isHidden)
        XCTAssertNil(ring.path)
        ring.update(frame: .quiet)
        XCTAssertFalse(ring.isHidden)
        XCTAssertEqual(ring.path, quietPath)
        XCTAssertEqual(ring.frame, outerFrame)
        XCTAssertEqual(ring.lineWidth, strokeWidth)
        XCTAssertTrue(ring.animationKeys()?.isEmpty ?? true)
    }

    func testHiddenFrameRemainsHiddenAfterCameraVisibilityAndGeometryUpdates() {
        let ring = AudioReactiveRingLayer()
        let face = CGRect(x: 45, y: 45, width: 220, height: 220)
        ring.configure(around: face, contentsScale: 2)
        ring.update(frame: .hidden)

        // The canvas also sets layer visibility when its camera state changes.
        ring.isHidden = false
        ring.configure(around: face, contentsScale: 2)
        ring.update(frame: .hidden)

        XCTAssertTrue(ring.isHidden)
        XCTAssertNil(ring.path)
    }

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
        view.ringLayer.update(frame: .quiet)
        let quiet = view.ringLayer.path
        view.needsDisplay = false

        view.ringLayer.update(frame: CameraEffectFrame(level: 0.9, hostTime: 12.5))

        XCTAssertNotEqual(view.ringLayer.path, quiet)
        XCTAssertTrue(view.ringLayer.superlayer === view.layer)
        XCTAssertTrue(view.contentLayer.mask === view.contentMask)
        XCTAssertNil(view.ringLayer.mask)
        XCTAssertNil(view.ringLayer.fillColor)
        XCTAssertEqual(view.ringLayer.strokeColor, NSColor.white.cgColor)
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
        let view = FloatingCameraView(frame: CGRect(x: 0, y: 0, width: 310, height: 310))
        view.configure(session: session, effectState: CameraEffectState())
        view.layout()
        XCTAssertEqual(view.contentLayer.frame, CGRect(x: 45, y: 45, width: 220, height: 220))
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
        let view = CameraDragView(frame: CGRect(x: 37, y: 19, width: 310, height: 310))
        parent.addSubview(view)
        XCTAssertEqual(view.faceFrame, CGRect(x: 45, y: 45, width: 220, height: 220))
        XCTAssertTrue(view.hitTest(CGPoint(x: 37 + 155, y: 19 + 155)) === view)
        XCTAssertTrue(view.hitTest(CGPoint(x: 37 + 44, y: 19 + 155)) === view)
        XCTAssertNil(view.hitTest(CGPoint(x: 37 + 39, y: 19 + 155)))
        XCTAssertNil(view.hitTest(CGPoint(x: 37 + 46, y: 19 + 46)))
        XCTAssertFalse(view.mouseDownCanMoveWindow)
        view.dismantle()
    }

    func testExpandedPanelClampsItsWholeArtworkInsideTheSelectedDisplay() {
        let display = CGRect(x: -1920, y: -200, width: 1920, height: 1080)
        for origin in [CGPoint(x: -5000, y: -4000), CGPoint(x: 5000, y: 4000)] {
            let face = CGRect(origin: origin, size: CGSize(width: 220, height: 220))
            let panel = AudioReactiveRingGeometry.outerFrame(for: face)
            let result = CameraDragView.clampedPanelFrame(panel, within: display)
            let expected = OverlayGeometry.clampedFrame(panel, within: display, inset: 1)
            XCTAssertEqual(result, expected)
            XCTAssertEqual(result.size, CGSize(width: 310, height: 310))
            XCTAssertTrue(display.insetBy(dx: 1, dy: 1).contains(result))
            let fittedFace = AudioReactiveRingGeometry.faceFrame(for: result)
            let faceInset: CGFloat = origin.x < display.minX
                ? fittedFace.minX - display.minX : display.maxX - fittedFace.maxX
            XCTAssertEqual(faceInset, 46, accuracy: 0.000_001)
        }
    }

    func testExpandedPanelShrinksAsAWholeOnDisplaysNarrowerThanItsPadding() {
        for display in [CGRect(x: -79, y: -60, width: 79, height: 60),
                        CGRect(x: -30, y: 100, width: 30, height: 300),
                        CGRect(x: 10, y: -40, width: 300, height: 40)] {
            let panel = CGRect(x: -5000, y: 5000, width: 310, height: 310)
            let result = CameraDragView.clampedPanelFrame(panel, within: display)
            let available = display.insetBy(dx: 1, dy: 1)
            XCTAssertTrue(available.insetBy(dx: -0.000_001, dy: -0.000_001).contains(result))
            XCTAssertEqual(result.width, min(available.width, available.height), accuracy: 0.000_001)
            XCTAssertEqual(result.width, result.height, accuracy: 0.000_001)
            XCTAssertGreaterThan(AudioReactiveRingGeometry.faceFrame(for: result).width, 0)
            XCTAssertEqual(CameraDragView.clampedPanelFrame(result, within: display), result)
        }
    }

    func testDetachedPreviewDoesNotStartPolling() {
        let view = NSView(frame: CGRect(x: 0, y: 0, width: 310, height: 310))
        let ring = AudioReactiveRingLayer()
        ring.configure(around: CGRect(x: 45, y: 45, width: 220, height: 220), contentsScale: 2)
        let animator = CameraRingAnimator(view: view, ringLayer: ring)
        let state = CameraEffectState()
        state.publish(CameraEffectFrame(level: 0.8, hostTime: 2))
        ring.update(frame: state.snapshot())
        XCTAssertFalse(ring.isHidden)
        animator.configure(effectState: state, enabled: true)
        animator.windowDidChange()
        XCTAssertFalse(animator.isPolling)
        XCTAssertTrue(ring.isHidden)
        XCTAssertNil(ring.path)
        ring.update(frame: .quiet)
        animator.dismantle()
        XCTAssertFalse(animator.isPolling)
        XCTAssertTrue(ring.isHidden)
        XCTAssertNil(ring.path)
    }
}
