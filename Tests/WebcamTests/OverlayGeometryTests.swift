import CoreGraphics
import XCTest
@testable import Horus

final class OverlayGeometryTests: XCTestCase {
    func testNormalizesCoordinatesOnDisplayWithNegativeOrigin() {
        let display = CGRect(x: -1920, y: -200, width: 1920, height: 1080)
        let panel = CGRect(x: -1728, y: -92, width: 480, height: 270)
        assertRect(OverlayGeometry.normalizedRect(panelFrame: panel, displayFrame: display),
                   equals: CGRect(x: 0.1, y: 0.1, width: 0.25, height: 0.25))
    }

    func testNormalizingClipsEveryDisplayEdge() {
        let display = CGRect(x: -100, y: 50, width: 200, height: 100)
        let cases: [(CGRect, CGRect)] = [
            (CGRect(x: -150, y: 25, width: 100, height: 75), CGRect(x: 0, y: 0, width: 0.25, height: 0.5)),
            (CGRect(x: 50, y: 125, width: 100, height: 75), CGRect(x: 0.75, y: 0.75, width: 0.25, height: 0.25)),
            (CGRect(x: -200, y: -50, width: 400, height: 300), CGRect(x: 0, y: 0, width: 1, height: 1)),
            (CGRect(x: 100, y: 50, width: 20, height: 20), .zero),
            (CGRect(x: 200, y: 200, width: 20, height: 20), .zero),
        ]
        for (panel, expected) in cases {
            assertRect(OverlayGeometry.normalizedRect(panelFrame: panel, displayFrame: display), equals: expected)
        }
    }

    func testNormalizingEmptyOrInvalidDisplayReturnsZero() {
        let panel = CGRect(x: 10, y: 20, width: 100, height: 100)
        XCTAssertEqual(OverlayGeometry.normalizedRect(panelFrame: panel, displayFrame: .zero), .zero)
        XCTAssertEqual(OverlayGeometry.normalizedRect(panelFrame: .null, displayFrame: panel), .zero)
    }

    func testNormalizationIsIndependentOfDisplayPosition() {
        let display = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let panel = CGRect(x: 1200, y: -50, width: 320, height: 240)
        let expected = OverlayGeometry.normalizedRect(panelFrame: panel, displayFrame: display)
        for offset in [CGPoint(x: -2560, y: 0), CGPoint(x: 100, y: -1080), CGPoint(x: -400, y: 900)] {
            assertRect(OverlayGeometry.normalizedRect(panelFrame: panel.offsetBy(dx: offset.x, dy: offset.y),
                                                       displayFrame: display.offsetBy(dx: offset.x, dy: offset.y)),
                       equals: expected)
        }
    }

    func testClampingMovesPanelInsideNegativeOriginDisplayWithInset() {
        let display = CGRect(x: -1920, y: -200, width: 1920, height: 1080)
        assertRect(OverlayGeometry.clampedFrame(CGRect(x: -2200, y: 800, width: 400, height: 300), within: display),
                   equals: CGRect(x: -1904, y: 564, width: 400, height: 300))
    }

    func testClampingPreservesFrameAlreadyInsideDisplay() {
        let display = CGRect(x: -1920, y: -200, width: 1920, height: 1080)
        let panel = CGRect(x: -1000, y: 0, width: 400, height: 300)
        XCTAssertEqual(OverlayGeometry.clampedFrame(panel, within: display), panel)
    }

    func testOversizedPanelShrinksProportionallyAndFitsWithinInsets() {
        let display = CGRect(x: -200, y: 50, width: 200, height: 100)
        let result = OverlayGeometry.clampedFrame(CGRect(x: -800, y: 400, width: 400, height: 200), within: display)
        assertRect(result, equals: CGRect(x: -184, y: 66, width: 136, height: 68))
        XCTAssertEqual(result.width / result.height, 2, accuracy: 0.000_001)
    }

    func testTinyDisplayDropsImpossibleInsetsAndKeepsPositivePanelSize() {
        let display = CGRect(x: -5, y: -10, width: 10, height: 20)
        let result = OverlayGeometry.clampedFrame(CGRect(x: 50, y: 50, width: 100, height: 100), within: display)
        assertRect(result, equals: CGRect(x: -5, y: 0, width: 10, height: 10))
        XCTAssertTrue(display.contains(result))
    }

    func testClampingIsIdempotentForMovedAndOversizedPanels() {
        let display = CGRect(x: -1440, y: 100, width: 1440, height: 900)
        for frame in [CGRect(x: -2000, y: -200, width: 320, height: 240),
                      CGRect(x: 100, y: 1500, width: 600, height: 450),
                      CGRect(x: -1000, y: 200, width: 4000, height: 3000)] {
            let result = OverlayGeometry.clampedFrame(frame, within: display)
            assertRect(OverlayGeometry.clampedFrame(result, within: display), equals: result)
            XCTAssertTrue(display.insetBy(dx: 16, dy: 16).contains(result))
        }
    }

    func testDefaultFrameIsLowerRightWithTwentyFourPointInset() {
        let display = CGRect(x: -1920, y: -200, width: 1920, height: 1080)
        assertRect(OverlayGeometry.defaultFrame(in: display, size: CGSize(width: 320, height: 240)),
                   equals: CGRect(x: -344, y: -176, width: 320, height: 240))
    }

    func testAnchorsReachAllFourCornersOnNegativeOriginDisplay() {
        let display = CGRect(x: -1920, y: -200, width: 1920, height: 1080)
        for (anchor, origin) in [(CGPoint(x: 0, y: 0), CGPoint(x: -1896, y: -176)),
                                 (CGPoint(x: 1, y: 0), CGPoint(x: -264, y: -176)),
                                 (CGPoint(x: 0, y: 1), CGPoint(x: -1896, y: 616)),
                                 (CGPoint(x: 1, y: 1), CGPoint(x: -264, y: 616))] {
            assertRect(OverlayGeometry.frame(size: CGSize(width: 240, height: 240), anchor: anchor, within: display),
                       equals: CGRect(origin: origin, size: CGSize(width: 240, height: 240)))
        }
    }

    func testAnchorAndFrameRoundTripAtEdgesAndInteriorPositions() {
        let display = CGRect(x: -2560, y: 144, width: 2560, height: 1440)
        for anchor in [CGPoint.zero, CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1),
                       CGPoint(x: 1, y: 1), CGPoint(x: 0.23, y: 0.67), CGPoint(x: 0.5, y: 0.5)] {
            let frame = OverlayGeometry.frame(size: CGSize(width: 320, height: 240), anchor: anchor, within: display)
            assertPoint(OverlayGeometry.anchor(for: frame, within: display), equals: anchor)
        }
    }

    func testFrameClampsAnchorValuesOutsideUnitInterval() {
        let display = CGRect(x: 100, y: -500, width: 800, height: 600)
        let frame = OverlayGeometry.frame(size: CGSize(width: 100, height: 150),
                                          anchor: CGPoint(x: -4, y: 8), within: display)
        assertRect(frame, equals: CGRect(x: 124, y: -74, width: 100, height: 150))
        assertPoint(OverlayGeometry.anchor(for: frame, within: display), equals: CGPoint(x: 0, y: 1))
    }

    func testAnchorClampsDraggedFrameAndReconstructsItsVisiblePosition() {
        let display = CGRect(x: -800, y: -400, width: 800, height: 600)
        let dragged = CGRect(x: -10_000, y: 10_000, width: 200, height: 100)
        let anchor = OverlayGeometry.anchor(for: dragged, within: display)
        assertPoint(anchor, equals: CGPoint(x: 0, y: 1))
        assertRect(OverlayGeometry.frame(size: dragged.size, anchor: anchor, within: display),
                   equals: OverlayGeometry.clampedFrame(dragged, within: display, inset: 24))
    }

    func testCameraDraggedOntoAnotherPhysicalMonitorStaysOnEachSelectedDisplay() {
        let displays = [
            CGRect(x: -1920, y: -200, width: 1920, height: 1080),
            CGRect(x: 0, y: 0, width: 1440, height: 900),
            CGRect(x: 0, y: 900, width: 1920, height: 1080),
        ]
        let cameraSize = CGSize(width: 320, height: 240)

        for (selectedIndex, selectedDisplay) in displays.enumerated() {
            var camera = OverlayGeometry.defaultFrame(in: selectedDisplay, size: cameraSize)
            for (otherIndex, otherDisplay) in displays.enumerated() where otherIndex != selectedIndex {
                // Model a real drag whose proposed panel lies wholly on a different physical screen.
                let proposed = CGRect(x: otherDisplay.midX - camera.width / 2,
                                      y: otherDisplay.midY - camera.height / 2,
                                      width: camera.width, height: camera.height)
                XCTAssertTrue(otherDisplay.contains(proposed))
                XCTAssertFalse(selectedDisplay.intersects(proposed))

                camera = OverlayGeometry.clampedFrame(proposed, within: selectedDisplay, inset: 24)
                XCTAssertTrue(selectedDisplay.insetBy(dx: 24, dy: 24).contains(camera))
                XCTAssertFalse(otherDisplay.intersects(camera))
                XCTAssertEqual(camera.size, cameraSize)

                let anchor = OverlayGeometry.anchor(for: camera, within: selectedDisplay)
                assertRect(OverlayGeometry.frame(size: cameraSize, anchor: anchor, within: selectedDisplay),
                           equals: camera)
                assertNormalizedCamera(camera, within: selectedDisplay)
            }
        }
    }

    func testCameraDraggedFromNegativeOriginScreenToScreenAboveStopsAtSelectedTopEdge() {
        let selectedDisplay = CGRect(x: -1920, y: -200, width: 1920, height: 1080)
        let screenAbove = CGRect(x: -1920, y: 880, width: 1920, height: 1080)
        let cameraSize = CGSize(width: 320, height: 240)
        let startingFrame = OverlayGeometry.frame(size: cameraSize, anchor: CGPoint(x: 0.5, y: 0.5),
                                                  within: selectedDisplay)
        var camera = startingFrame

        for distance in stride(from: CGFloat(180), through: 1440, by: 180) {
            let proposed = startingFrame.offsetBy(dx: 0, dy: distance)
            camera = OverlayGeometry.clampedFrame(proposed, within: selectedDisplay, inset: 24)
            XCTAssertTrue(selectedDisplay.insetBy(dx: 24, dy: 24).contains(camera))
            XCTAssertFalse(screenAbove.intersects(camera))
            assertNormalizedCamera(camera, within: selectedDisplay)
        }

        XCTAssertTrue(screenAbove.contains(startingFrame.offsetBy(dx: 0, dy: 1440)))
        XCTAssertEqual(camera.maxY, selectedDisplay.maxY - 24, accuracy: 0.000_001)
        XCTAssertEqual(camera.midX, startingFrame.midX, accuracy: 0.000_001)
        assertPoint(OverlayGeometry.anchor(for: camera, within: selectedDisplay), equals: CGPoint(x: 0.5, y: 1))
    }

    func testCameraCanReturnFromBoundaryAfterDragOntoAdjacentNegativeOriginMonitor() {
        let selectedDisplay = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let screenToLeft = CGRect(x: -1920, y: -200, width: 1920, height: 1080)
        let startingFrame = CGRect(x: 560, y: 330, width: 320, height: 240)
        let dragDistances: [CGFloat] = [-400, -800, -1600, -800, -400, 0]
        var camera = startingFrame

        for distance in dragDistances {
            let proposed = startingFrame.offsetBy(dx: distance, dy: 0)
            camera = OverlayGeometry.clampedFrame(proposed, within: selectedDisplay, inset: 24)
            XCTAssertTrue(selectedDisplay.insetBy(dx: 24, dy: 24).contains(camera))
            XCTAssertFalse(screenToLeft.intersects(camera))
            XCTAssertEqual(camera.minX, max(24, proposed.minX), accuracy: 0.000_001)
            assertNormalizedCamera(camera, within: selectedDisplay)
        }

        XCTAssertTrue(screenToLeft.contains(startingFrame.offsetBy(dx: -1600, dy: 0)))
        assertRect(camera, equals: startingFrame)
    }

    func testOversizedPlacementPreservesAspectAndCentersAnchorOnFixedAxis() {
        let display = CGRect(x: -200, y: 50, width: 200, height: 100)
        let frame = OverlayGeometry.frame(size: CGSize(width: 400, height: 200),
                                          anchor: CGPoint(x: 1, y: 0), within: display)
        assertRect(frame, equals: CGRect(x: -128, y: 74, width: 104, height: 52))
        XCTAssertEqual(frame.width / frame.height, 2, accuracy: 0.000_001)
        let anchor = OverlayGeometry.anchor(for: frame, within: display)
        assertPoint(anchor, equals: CGPoint(x: 1, y: 0.5))
        assertRect(OverlayGeometry.frame(size: frame.size, anchor: anchor, within: display), equals: frame)
    }

    func testPlacementOnTinyDisplayUsesSameInsetFallbackAsClamping() {
        let display = CGRect(x: -5, y: -10, width: 10, height: 20)
        let frame = OverlayGeometry.frame(size: CGSize(width: 100, height: 100),
                                          anchor: CGPoint(x: 1, y: 1), within: display)
        assertRect(frame, equals: CGRect(x: -5, y: 0, width: 10, height: 10))
        assertPoint(OverlayGeometry.anchor(for: frame, within: display), equals: CGPoint(x: 0.5, y: 1))
    }

    func testPreviewAndDesktopPreserveTheSamePlacementAnchor() {
        let anchor = CGPoint(x: 0.8, y: 0.2)
        let display = CGRect(x: -1920, y: -200, width: 1920, height: 1080)
        let preview = CGRect(x: 0, y: 0, width: 480, height: 270)
        let desktopFrame = OverlayGeometry.frame(size: CGSize(width: 220, height: 220), anchor: anchor, within: display)
        let previewFrame = OverlayGeometry.frame(size: CGSize(width: 72, height: 72), anchor: anchor,
                                                 within: preview, inset: 12)
        assertPoint(OverlayGeometry.anchor(for: desktopFrame, within: display), equals: anchor)
        assertPoint(OverlayGeometry.anchor(for: previewFrame, within: preview, inset: 12), equals: anchor)
    }

    func testPreviewBottomAnchorMapsToLowerEdgeInTopLeftCoordinates() {
        let preview = CGRect(x: 0, y: 0, width: 480, height: 270)
        let frame = OverlayGeometry.frame(size: CGSize(width: 72, height: 72), anchor: CGPoint(x: 1, y: 0),
                                          within: preview, inset: 12)
        assertPoint(CGPoint(x: frame.midX, y: preview.height - frame.midY), equals: CGPoint(x: 432, y: 222))
    }

    func testDraggingDownInPreviewDecreasesBottomLeftAnchor() {
        let preview = CGRect(x: 0, y: 0, width: 480, height: 270)
        let frame = OverlayGeometry.frame(size: CGSize(width: 72, height: 72), anchor: CGPoint(x: 0.5, y: 0.5),
                                          within: preview, inset: 12)
        // SwiftUI drag moves right/down; AppKit placement moves right/up.
        let dragged = frame.offsetBy(dx: 96, dy: -43.5)
        assertPoint(OverlayGeometry.anchor(for: dragged, within: preview, inset: 12),
                    equals: CGPoint(x: 0.75, y: 0.25))
    }

    func testPlacementRejectsNonfiniteOrEmptyGeometry() {
        let display = CGRect(x: -1920, y: -200, width: 1920, height: 1080)
        let size = CGSize(width: 220, height: 220)
        XCTAssertEqual(OverlayGeometry.frame(size: size, anchor: CGPoint(x: CGFloat.nan, y: 0), within: display), .zero)
        XCTAssertEqual(OverlayGeometry.frame(size: CGSize(width: CGFloat.infinity, height: 220), anchor: .zero,
                                             within: display), .zero)
        XCTAssertEqual(OverlayGeometry.frame(size: size, anchor: .zero, within: .null), .zero)
        XCTAssertEqual(OverlayGeometry.frame(size: .zero, anchor: .zero, within: display), .zero)
        XCTAssertEqual(OverlayGeometry.anchor(for: .null, within: display), .zero)
        XCTAssertEqual(OverlayGeometry.anchor(for: CGRect(origin: .zero, size: size), within: .zero), .zero)
    }

    func testOutputSizeDownscalesLandscapeAndPortraitEqually() {
        XCTAssertEqual(OverlayGeometry.outputSize(displaySize: CGSize(width: 3840, height: 2160)),
                       CGSize(width: 2560, height: 1440))
        XCTAssertEqual(OverlayGeometry.outputSize(displaySize: CGSize(width: 2160, height: 3840)),
                       CGSize(width: 1440, height: 2560))
    }

    func testOutputSizeRoundsOddDimensionsDownAndNeverUpscales() {
        XCTAssertEqual(OverlayGeometry.outputSize(displaySize: CGSize(width: 1919, height: 1079)),
                       CGSize(width: 1918, height: 1078))
        XCTAssertEqual(OverlayGeometry.outputSize(displaySize: CGSize(width: 1280, height: 720)),
                       CGSize(width: 1280, height: 720))
        XCTAssertEqual(OverlayGeometry.outputSize(displaySize: CGSize(width: 3000, height: 2000), maxDimension: 1001),
                       CGSize(width: 1000, height: 666))
    }

    func testOutputSizeHasEvenBoundedDimensionsAcrossCommonDisplaySizes() {
        for input in [CGSize(width: 3024, height: 1964), CGSize(width: 5120, height: 1440),
                      CGSize(width: 1080, height: 1920), CGSize(width: 1365, height: 767)] {
            let output = OverlayGeometry.outputSize(displaySize: input)
            XCTAssertEqual(output.width.truncatingRemainder(dividingBy: 2), 0)
            XCTAssertEqual(output.height.truncatingRemainder(dividingBy: 2), 0)
            XCTAssertLessThanOrEqual(output.width, min(input.width, 2560))
            XCTAssertLessThanOrEqual(output.height, min(input.height, 2560))
            let scale = min(1, 2560 / max(input.width, input.height))
            // Flooring to even dimensions may remove less than two pixels per axis.
            XCTAssertLessThan(input.width * scale - output.width, 2)
            XCTAssertLessThan(input.height * scale - output.height, 2)
        }
    }

    func testOutputSizeEnforcesMinimumForTinyOrInvalidInput() {
        for input in [CGSize.zero, CGSize(width: 1, height: 1), CGSize(width: -10, height: 100),
                      CGSize(width: CGFloat.infinity, height: 100)] {
            XCTAssertEqual(OverlayGeometry.outputSize(displaySize: input), CGSize(width: 2, height: 2))
        }
    }

    private func assertPoint(_ actual: CGPoint, equals expected: CGPoint,
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.x, expected.x, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(actual.y, expected.y, accuracy: 0.000_001, file: file, line: line)
    }

    private func assertNormalizedCamera(_ camera: CGRect, within display: CGRect,
                                        file: StaticString = #filePath, line: UInt = #line) {
        let normalized = OverlayGeometry.normalizedRect(panelFrame: camera, displayFrame: display)
        XCTAssertGreaterThan(normalized.width, 0, file: file, line: line)
        XCTAssertGreaterThan(normalized.height, 0, file: file, line: line)
        XCTAssertGreaterThanOrEqual(normalized.minX, 0, file: file, line: line)
        XCTAssertGreaterThanOrEqual(normalized.minY, 0, file: file, line: line)
        XCTAssertLessThanOrEqual(normalized.maxX, 1, file: file, line: line)
        XCTAssertLessThanOrEqual(normalized.maxY, 1, file: file, line: line)
        XCTAssertEqual(normalized.width, camera.width / display.width, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(normalized.height, camera.height / display.height, accuracy: 0.000_001, file: file, line: line)
        assertRect(CGRect(x: display.minX + normalized.minX * display.width,
                          y: display.minY + normalized.minY * display.height,
                          width: normalized.width * display.width,
                          height: normalized.height * display.height),
                   equals: camera, file: file, line: line)
    }

    private func assertRect(_ actual: CGRect, equals expected: CGRect,
                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.origin.x, expected.origin.x, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(actual.origin.y, expected.origin.y, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(actual.width, expected.width, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(actual.height, expected.height, accuracy: 0.000_001, file: file, line: line)
    }
}
