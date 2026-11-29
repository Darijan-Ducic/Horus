import AppKit
import AVFoundation
import XCTest
@testable import Horus

@MainActor
final class CameraBorderResizeUITests: XCTestCase {
    func testHitRegionIncludesOnlyTheFaceAndItsNarrowBorderBand() {
        let parent = NSView(frame: CGRect(x: 0, y: 0, width: 700, height: 600))
        let view = CameraDragView(frame: CGRect(x: 37, y: 19, width: 298, height: 298))
        parent.addSubview(view)
        defer { view.dismantle() }
        let face = view.faceFrame
        func point(_ local: CGPoint) -> CGPoint {
            CGPoint(x: local.x + view.frame.minX, y: local.y + view.frame.minY)
        }

        XCTAssertTrue(view.hitTest(point(CGPoint(x: face.midX, y: face.midY))) === view)
        XCTAssertTrue(view.hitTest(point(CGPoint(x: face.maxX + 4, y: face.midY))) === view)
        XCTAssertTrue(view.hitTest(point(CGPoint(x: face.minX - 4, y: face.midY))) === view)
        XCTAssertNil(view.hitTest(point(CGPoint(x: face.maxX + 6, y: face.midY))))
        XCTAssertNil(view.hitTest(point(CGPoint(x: face.midX, y: face.maxY + 20))))
        XCTAssertNil(view.hitTest(point(CGPoint(x: face.minX + 1, y: face.minY + 1))))
        XCTAssertEqual(view.subviews.count, 1)
        XCTAssertTrue(view.subviews.first === view.cameraView)
        XCTAssertFalse(view.mouseDownCanMoveWindow)
    }

    func testBorderDragResizesAroundTheInitialCenterWhileInsideDragMoves() {
        let fixture = FloatingFixture()
        defer { fixture.close() }
        let face = fixture.face
        let border = CGPoint(x: face.maxX + 1, y: face.midY)

        XCTAssertTrue(fixture.view.beginDrag(at: border))
        fixture.view.continueDrag(at: offset(border, x: 30))
        assertRequestedResize(fixture, diameter: face.width + 60, center: center(face))
        XCTAssertEqual(fixture.resizeFrames.count, 1)
        fixture.view.endDrag()

        let beforeMove = fixture.panel.frame
        let inside = CGPoint(x: fixture.face.maxX - 6, y: fixture.face.midY)
        XCTAssertTrue(fixture.view.beginDrag(at: inside))
        fixture.view.continueDrag(at: offset(inside, x: 50, y: 15))
        assertRect(fixture.panel.frame, equals: beforeMove.offsetBy(dx: 50, dy: 15))
        XCTAssertEqual(fixture.resizeFrames.count, 1)
        fixture.view.endDrag()
        XCTAssertFalse(fixture.session.isRunning)
    }

    func testBorderModeStaysLatchedWhenPointerCrossesTheInnerDisk() {
        let fixture = FloatingFixture()
        defer { fixture.close() }
        let original = fixture.face
        let border = CGPoint(x: original.maxX, y: original.midY)

        XCTAssertTrue(fixture.view.beginDrag(at: border))
        fixture.view.continueDrag(at: CGPoint(x: original.midX, y: original.midY))
        assertRequestedResize(fixture, diameter: 150, center: center(original))
        fixture.view.continueDrag(at: border)
        assertRequestedResize(fixture, diameter: original.width, center: center(original))
        assertRect(fixture.face, equals: original)
        XCTAssertEqual(fixture.resizeFrames.count, 2)
        fixture.view.endDrag()
    }

    func testSizeLimitsReverseUsingTheInitialGlobalPointerAndFrame() {
        let fixture = FloatingFixture()
        defer { fixture.close() }
        let original = fixture.face
        let start = CGPoint(x: original.maxX, y: original.midY)

        XCTAssertTrue(fixture.view.beginDrag(at: start))
        fixture.view.continueDrag(at: offset(start, x: 1000))
        assertRequestedResize(fixture, diameter: 360, center: center(original))
        fixture.view.continueDrag(at: offset(start, x: -1000))
        assertRequestedResize(fixture, diameter: 150, center: center(original))
        fixture.view.continueDrag(at: start)
        assertRequestedResize(fixture, diameter: original.width, center: center(original))
        assertRect(fixture.face, equals: original)
        XCTAssertEqual(fixture.resizeFrames.count, 3)
        fixture.view.endDrag()
    }

    func testPanelOriginAndConfigureFeedbackDoNotDriftOrCancelAResize() {
        let fixture = FloatingFixture()
        defer { fixture.close() }
        fixture.configureAfterResize = true
        let original = fixture.face
        let originalPanel = fixture.panel.frame
        let start = CGPoint(x: original.maxX, y: original.midY)

        XCTAssertTrue(fixture.view.beginDrag(at: start))
        fixture.view.continueDrag(at: offset(start, x: 40))
        XCTAssertNotEqual(fixture.panel.frame.origin, originalPanel.origin)
        assertRequestedResize(fixture, diameter: original.width + 80, center: center(original))
        fixture.view.continueDrag(at: offset(start, x: 10))
        assertRequestedResize(fixture, diameter: original.width + 20, center: center(original))
        fixture.view.continueDrag(at: start)
        assertRequestedResize(fixture, diameter: original.width, center: center(original))
        assertRect(fixture.panel.frame, equals: originalPanel)
        XCTAssertEqual(fixture.resizeFrames.count, 3)
        fixture.view.endDrag()
    }

    func testTangentialBorderDragDoesNotChangeSizeOrCenter() {
        let fixture = FloatingFixture()
        defer { fixture.close() }
        let original = fixture.face
        let start = CGPoint(x: original.maxX, y: original.midY)

        XCTAssertTrue(fixture.view.beginDrag(at: start))
        fixture.view.continueDrag(at: offset(start, y: 80))
        assertRequestedResize(fixture, diameter: original.width, center: center(original))
        assertRect(fixture.face, equals: original)
        fixture.view.endDrag()
    }

    func testResizeAtDisplayEdgeFitsTheWholeArtworkAndCanReverse() {
        let fixture = FloatingFixture()
        defer { fixture.close() }
        let display = fixture.display
        let placed = CameraPlacementGeometry.frame(size: CGSize(width: 220, height: 220),
            anchor: CGPoint(x: 1, y: 1), within: display)
        fixture.panel.setFrame(AudioReactiveRingGeometry.outerFrame(for: placed), display: false)
        let original = fixture.face
        let start = CGPoint(x: original.maxX, y: original.midY)

        XCTAssertTrue(fixture.view.beginDrag(at: start))
        fixture.view.continueDrag(at: offset(start, x: 70))
        let expanded = CameraPlacementGeometry.frame(size: CGSize(width: 360, height: 360),
            anchor: CGPoint(x: 1, y: 1), within: display)
        assertRequestedResize(fixture, diameter: 360, center: center(expanded))
        let requested = fixture.resizeFrames.last ?? .zero
        XCTAssertTrue(display.insetBy(dx: 1, dy: 1).insetBy(dx: -0.000_001, dy: -0.000_001)
            .contains(AudioReactiveRingGeometry.outerFrame(for: requested)))
        // The model's one-point safety inset absorbs native panel frame quantization.
        XCTAssertTrue(display.insetBy(dx: -0.000_001, dy: -0.000_001).contains(fixture.panel.frame))
        fixture.view.continueDrag(at: start)
        assertRequestedResize(fixture, diameter: original.width, center: center(original))
        assertRect(fixture.face, equals: original)
        fixture.view.endDrag()
    }

    func testSuspendAndResumeCancelUntilMouseUp() {
        let fixture = FloatingFixture()
        defer { fixture.close() }
        let original = fixture.face
        let start = CGPoint(x: fixture.face.maxX, y: fixture.face.midY)
        XCTAssertTrue(fixture.view.beginDrag(at: start))
        fixture.view.continueDrag(at: offset(start, x: 20))
        assertRequestedResize(fixture, diameter: original.width + 40, center: center(original))
        let resized = fixture.face

        fixture.view.suspend()
        XCTAssertNil(fixture.view.hitTest(CGPoint(x: fixture.view.faceFrame.midX,
                                                y: fixture.view.faceFrame.midY)))
        fixture.configure()
        fixture.view.continueDrag(at: offset(start, x: 50))
        assertRect(fixture.face, equals: resized)
        XCTAssertEqual(fixture.resizeFrames.count, 1)
        XCTAssertFalse(fixture.view.beginDrag(at: CGPoint(x: resized.maxX, y: resized.midY)))
        fixture.view.endDrag()

        let nextStart = CGPoint(x: resized.maxX, y: resized.midY)
        XCTAssertTrue(fixture.view.beginDrag(at: nextStart))
        fixture.view.continueDrag(at: offset(nextStart, x: 10))
        assertRequestedResize(fixture, diameter: resized.width + 20, center: center(resized))
        fixture.view.endDrag()
        XCTAssertFalse(fixture.session.isRunning)
    }

    func testDisabledMovementCancelsUntilMouseUpAfterReenabling() {
        let fixture = FloatingFixture()
        defer { fixture.close() }
        let original = fixture.face
        let start = CGPoint(x: original.maxX, y: original.midY)
        XCTAssertTrue(fixture.view.beginDrag(at: start))
        fixture.movementEnabled = false
        fixture.configure()
        fixture.movementEnabled = true
        fixture.configure()

        fixture.view.continueDrag(at: offset(start, x: 50))
        assertRect(fixture.face, equals: original)
        XCTAssertTrue(fixture.resizeFrames.isEmpty)
        XCTAssertFalse(fixture.view.beginDrag(at: start))
        fixture.view.endDrag()
        XCTAssertTrue(fixture.view.beginDrag(at: start))
        fixture.view.continueDrag(at: offset(start, x: 10))
        assertRequestedResize(fixture, diameter: original.width + 20, center: center(original))
        fixture.view.endDrag()
    }

    func testPhysicalDisplayBoundsChangeCancelsUntilMouseUpEvenAfterRestoringThem() {
        let fixture = FloatingFixture()
        defer { fixture.close() }
        let original = fixture.face
        let display = fixture.display
        let start = CGPoint(x: original.maxX, y: original.midY)
        XCTAssertTrue(fixture.view.beginDrag(at: start))
        fixture.display = display.offsetBy(dx: 20, dy: 0)
        fixture.view.movementContextDidChange()
        fixture.display = display

        fixture.view.continueDrag(at: offset(start, x: 50))
        assertRect(fixture.face, equals: original)
        XCTAssertTrue(fixture.resizeFrames.isEmpty)
        fixture.view.endDrag()
        XCTAssertTrue(fixture.view.beginDrag(at: start))
        fixture.view.continueDrag(at: offset(start, x: 10))
        assertRequestedResize(fixture, diameter: original.width + 20, center: center(original))
        fixture.view.endDrag()
    }

    func testDetachingFromTheWindowCancelsAndDismantlingRemovesInteraction() {
        let fixture = FloatingFixture()
        defer { fixture.close() }
        let original = fixture.face
        let start = CGPoint(x: original.maxX, y: original.midY)
        XCTAssertTrue(fixture.view.beginDrag(at: start))
        fixture.panel.contentView = nil
        fixture.panel.contentView = fixture.view
        fixture.view.continueDrag(at: offset(start, x: 30))
        XCTAssertTrue(fixture.resizeFrames.isEmpty)
        fixture.view.endDrag()

        XCTAssertTrue(fixture.view.beginDrag(at: start))
        fixture.view.dismantle()
        fixture.view.continueDrag(at: offset(start, x: 30))
        XCTAssertTrue(fixture.resizeFrames.isEmpty)
        XCTAssertNil(fixture.view.hitTest(CGPoint(x: fixture.view.faceFrame.midX,
                                                y: fixture.view.faceFrame.midY)))
        fixture.configure()
        fixture.view.endDrag()
        XCTAssertFalse(fixture.view.beginDrag(at: start))
        XCTAssertNil(fixture.view.cameraView.previewLayer.session)
        XCTAssertFalse(fixture.session.isRunning)
    }

    private func offset(_ point: CGPoint, x: CGFloat = 0, y: CGFloat = 0) -> CGPoint {
        CGPoint(x: point.x + x, y: point.y + y)
    }

    private func center(_ rect: CGRect) -> CGPoint { CGPoint(x: rect.midX, y: rect.midY) }

    private func assertRequestedResize(_ fixture: FloatingFixture, diameter: CGFloat, center: CGPoint,
                                       file: StaticString = #filePath, line: UInt = #line) {
        guard let requested = fixture.resizeFrames.last else {
            XCTFail("The border gesture must deliver a resize callback", file: file, line: line)
            return
        }
        let expected = CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2,
                              width: diameter, height: diameter)
        assertRect(requested, equals: expected, file: file, line: line)

        // AppKit quantizes an NSPanel's origin/size to native window units. A requested
        // 280-point face needs a 379.2727-point outer frame, for example, which can
        // become a 380-point panel and a 280.5369-point rendered face. Keep callback
        // math exact; allow at most one point only where the native frame is applied.
        let requestedOuter = AudioReactiveRingGeometry.outerFrame(for: requested)
        assertRect(fixture.panel.frame, equals: requestedOuter, accuracy: 1,
                   file: file, line: line)
        assertRect(fixture.face, equals: AudioReactiveRingGeometry.faceFrame(for: fixture.panel.frame),
                   file: file, line: line)
        XCTAssertEqual(fixture.face.width, fixture.face.height, accuracy: 0.000_001,
                       file: file, line: line)
    }

    private func assertRect(_ actual: CGRect, equals expected: CGRect,
                            accuracy: CGFloat = 0.000_001,
                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.minX, expected.minX, accuracy: accuracy, file: file, line: line)
        XCTAssertEqual(actual.minY, expected.minY, accuracy: accuracy, file: file, line: line)
        XCTAssertEqual(actual.width, expected.width, accuracy: accuracy, file: file, line: line)
        XCTAssertEqual(actual.height, expected.height, accuracy: accuracy, file: file, line: line)
    }
}

/// Invisible windows and an unstarted session exercise AppKit sizing without device capture.
@MainActor
private final class FloatingFixture {
    let session = AVCaptureSession()
    let view: CameraDragView
    let panel: NSPanel
    var display = CGRect(x: -1920, y: -200, width: 1920, height: 1080)
    var movementEnabled = true
    var configureAfterResize = false
    var resizeFrames: [CGRect] = []

    var face: CGRect { panel.convertToScreen(view.convert(view.faceFrame, to: nil)) }

    init() {
        let initialFace = CGRect(x: -1050, y: 150, width: 220, height: 220)
        let outer = AudioReactiveRingGeometry.outerFrame(for: initialFace)
        panel = NSPanel(contentRect: outer, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        view = CameraDragView(frame: CGRect(origin: .zero, size: outer.size))
        panel.contentView = view
        view.movementBounds = { [weak self] in self?.display }
        view.canMove = { [weak self] in self?.movementEnabled == true }
        view.onResize = { [weak self] face in
            guard let self else { return }
            resizeFrames.append(face)
            panel.setFrame(AudioReactiveRingGeometry.outerFrame(for: face), display: false)
            view.layoutSubtreeIfNeeded()
            if configureAfterResize { configure() }
        }
        configure()
    }

    func configure() { view.configure(session: session, effectState: CameraEffectState()) }
    func close() { view.dismantle(); panel.close() }
}
