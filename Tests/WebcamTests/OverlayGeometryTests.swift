import CoreGraphics
import XCTest
@testable import Webcam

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

    private func assertRect(_ actual: CGRect, equals expected: CGRect,
                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.origin.x, expected.origin.x, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(actual.origin.y, expected.origin.y, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(actual.width, expected.width, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(actual.height, expected.height, accuracy: 0.000_001, file: file, line: line)
    }
}
