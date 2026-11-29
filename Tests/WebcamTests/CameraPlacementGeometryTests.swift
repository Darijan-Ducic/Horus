import CoreGraphics
import XCTest
@testable import Horus

final class CameraPlacementGeometryTests: XCTestCase {
    private let faceSize = CGSize(width: 220, height: 220)

    func testAllCornersKeepThe220PointFaceAndItsWhole298PointPanelOnTheSelectedDisplay() {
        for display in [CGRect(x: -1920, y: -200, width: 1920, height: 1080),
                        CGRect(x: 0, y: 900, width: 1440, height: 900)] {
            for anchor in [CGPoint.zero, CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 1)] {
                let face = CameraPlacementGeometry.frame(size: faceSize, anchor: anchor, within: display)
                let expected = CGRect(x: anchor.x == 0 ? display.minX + 40 : display.maxX - 260,
                                      y: anchor.y == 0 ? display.minY + 40 : display.maxY - 260,
                                      width: 220, height: 220)
                assertRect(face, equals: expected)
                let outer = AudioReactiveRingGeometry.outerFrame(for: face)
                XCTAssertEqual(outer.size, CGSize(width: 298, height: 298))
                XCTAssertTrue(display.insetBy(dx: 1, dy: 1).contains(outer))
                assertPoint(CameraPlacementGeometry.anchor(for: face, within: display), equals: anchor)
            }
        }
    }

    func testFaceAndAnchorRoundTripAtCornersAndInteriorPositions() {
        let display = CGRect(x: -2560, y: 144, width: 2560, height: 1440)
        for anchor in [CGPoint.zero, CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1),
                       CGPoint(x: 1, y: 1), CGPoint(x: 0.23, y: 0.67), CGPoint(x: 0.5, y: 0.5)] {
            let face = CameraPlacementGeometry.frame(size: faceSize, anchor: anchor, within: display)
            let recovered = CameraPlacementGeometry.anchor(for: face, within: display)
            assertPoint(recovered, equals: anchor)
            assertRect(CameraPlacementGeometry.frame(size: faceSize, anchor: recovered, within: display),
                       equals: face)
        }
    }

    func testDraggedFaceClampsItsFullPanelBeforeRecoveringTheAnchor() {
        let display = CGRect(x: -1920, y: -200, width: 1920, height: 1080)
        let proposed = CGRect(x: -10_000, y: 10_000, width: 220, height: 220)
        let anchor = CameraPlacementGeometry.anchor(for: proposed, within: display)
        assertPoint(anchor, equals: CGPoint(x: 0, y: 1))
        assertRect(CameraPlacementGeometry.frame(size: faceSize, anchor: anchor, within: display),
                   equals: CGRect(x: -1880, y: 620, width: 220, height: 220))
    }

    func testDisplaysSmallerThanThePaddingFitTheWholePanelProportionally() {
        for display in [CGRect(x: -79, y: -60, width: 79, height: 60),
                        CGRect(x: -30, y: 100, width: 30, height: 300),
                        CGRect(x: 10, y: -40, width: 300, height: 40)] {
            let available = display.insetBy(dx: 1, dy: 1)
            let outerDiameter = min(available.width, available.height)
            for anchor in [CGPoint.zero, CGPoint(x: 1, y: 1), CGPoint(x: 0.23, y: 0.67)] {
                let face = CameraPlacementGeometry.frame(size: faceSize, anchor: anchor, within: display)
                let outer = AudioReactiveRingGeometry.outerFrame(for: face)
                XCTAssertGreaterThan(face.width, 0)
                XCTAssertEqual(face.width, 220 * outerDiameter / 298, accuracy: 0.000_001)
                XCTAssertEqual(face.width, face.height, accuracy: 0.000_001)
                XCTAssertEqual(outer.width, outerDiameter, accuracy: 0.000_001)
                XCTAssertTrue(available.insetBy(dx: -0.000_001, dy: -0.000_001).contains(outer))
                let recovered = CameraPlacementGeometry.anchor(for: face, within: display)
                assertRect(CameraPlacementGeometry.frame(size: faceSize, anchor: recovered, within: display),
                           equals: face)
            }
        }
    }

    func testPreviewAndRecordingUseTheSameFacePixelsIncludingAtDisplayEdges() {
        let display = CGRect(x: -1920, y: -200, width: 1920, height: 1080)
        let preview = CGRect(x: 0, y: 0, width: 480, height: 270)
        let scale = preview.width / display.width
        for anchor in [CGPoint.zero, CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1),
                       CGPoint(x: 1, y: 1), CGPoint(x: 0.23, y: 0.67)] {
            let desktopFace = CameraPlacementGeometry.frame(size: faceSize, anchor: anchor, within: display)
            let previewFace = CameraPlacementGeometry.frame(
                size: CGSize(width: faceSize.width * scale, height: faceSize.height * scale),
                anchor: anchor, within: preview, outerInset: scale)
            let recorded = OverlayGeometry.normalizedRect(panelFrame: desktopFace, displayFrame: display)
            let previewNormalized = OverlayGeometry.normalizedRect(panelFrame: previewFace, displayFrame: preview)
            assertRect(previewNormalized, equals: recorded)
            // At a 2x recording scale, both surfaces must identify the same camera pixels.
            let recordedPixels = CGRect(x: recorded.minX * 3840, y: recorded.minY * 2160,
                                        width: recorded.width * 3840, height: recorded.height * 2160)
            assertRect(recordedPixels, equals: CGRect(x: previewFace.minX * 8, y: previewFace.minY * 8,
                                                     width: previewFace.width * 8, height: previewFace.height * 8))
            assertPoint(CameraPlacementGeometry.anchor(for: previewFace, within: preview, outerInset: scale),
                        equals: anchor)
        }
    }

    private func assertPoint(_ actual: CGPoint, equals expected: CGPoint,
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.x, expected.x, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(actual.y, expected.y, accuracy: 0.000_001, file: file, line: line)
    }

    private func assertRect(_ actual: CGRect, equals expected: CGRect,
                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.minX, expected.minX, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(actual.minY, expected.minY, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(actual.width, expected.width, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(actual.height, expected.height, accuracy: 0.000_001, file: file, line: line)
    }
}
