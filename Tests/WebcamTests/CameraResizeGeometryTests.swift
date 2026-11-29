import CoreGraphics
import XCTest
@testable import Horus

final class CameraResizeGeometryTests: XCTestCase {
    private let display = CGRect(x: -1000, y: -800, width: 2000, height: 1600)
    private let face = CGRect(x: -110, y: -110, width: 220, height: 220)

    func testDiameterPreferenceUsesExactLimitsAndFiniteDefault() {
        XCTAssertEqual(CameraResizeGeometry.minimumDiameter, 150)
        XCTAssertEqual(CameraResizeGeometry.maximumDiameter, 360)
        XCTAssertEqual(CameraResizeGeometry.defaultDiameter, 220)
        let cases: [(CGFloat, CGFloat)] = [(-100, 150), (0, 150), (120, 150), (149, 150),
                                           (150, 150), (151, 151), (220, 220), (360, 360), (361, 360)]
        for (requested, expected) in cases {
            XCTAssertEqual(CameraResizeGeometry.clampedDiameter(requested), expected)
        }
        for invalid in [CGFloat.nan, .infinity, -.infinity] {
            XCTAssertEqual(CameraResizeGeometry.clampedDiameter(invalid), 220)
        }
    }

    func testEdgeBandIncludesBothSidesOfCircumferenceAndLeavesInnerDiskMovable() {
        XCTAssertEqual(CameraResizeGeometry.region(at: .zero, face: face), .move)
        XCTAssertEqual(CameraResizeGeometry.region(at: CGPoint(x: 104.999, y: 0), face: face), .move)
        for x in [CGFloat(105), 110, 115] {
            XCTAssertEqual(CameraResizeGeometry.region(at: CGPoint(x: x, y: 0), face: face), .resize)
        }
        XCTAssertNil(CameraResizeGeometry.region(at: CGPoint(x: 115.001, y: 0), face: face))
        XCTAssertNil(CameraResizeGeometry.region(at: CGPoint(x: 110, y: 110), face: face))
    }

    func testAllEdgesAndDiagonalsSelectResizeUsingCircularDistance() {
        for direction in directions {
            let edge = CGPoint(x: direction.x * 110, y: direction.y * 110)
            let inside = CGPoint(x: direction.x * 100, y: direction.y * 100)
            let outside = CGPoint(x: direction.x * 120, y: direction.y * 120)
            XCTAssertEqual(CameraResizeGeometry.region(at: edge, face: face), .resize)
            XCTAssertEqual(CameraResizeGeometry.region(at: inside, face: face), .move)
            XCTAssertNil(CameraResizeGeometry.region(at: outside, face: face))
        }
    }

    func testTinyFaceCapsBandAtOneThirdOfRadius() {
        let tiny = CGRect(x: -3, y: -3, width: 6, height: 6)
        XCTAssertEqual(CameraResizeGeometry.region(at: .zero, face: tiny), .move)
        XCTAssertEqual(CameraResizeGeometry.region(at: CGPoint(x: 1.999, y: 0), face: tiny), .move)
        for x in [CGFloat(2), 3, 4] {
            XCTAssertEqual(CameraResizeGeometry.region(at: CGPoint(x: x, y: 0), face: tiny), .resize)
        }
        XCTAssertNil(CameraResizeGeometry.region(at: CGPoint(x: 4.001, y: 0), face: tiny))
        XCTAssertEqual(CameraResizeGeometry.region(at: CGPoint(x: 109, y: 0), face: face, edgeWidth: 0), .move)
        XCTAssertEqual(CameraResizeGeometry.region(at: CGPoint(x: 110, y: 0), face: face, edgeWidth: 0), .resize)
    }

    func testOutwardAndInwardDragsOnEveryEdgeAndDiagonalPreserveCenter() {
        for direction in directions {
            let start = CGPoint(x: direction.x * 110, y: direction.y * 110)
            for radialDelta in [CGFloat(-30), 20] {
                let pointer = CGPoint(x: start.x + direction.x * radialDelta,
                                      y: start.y + direction.y * radialDelta)
                let diameter = 220 + 2 * radialDelta
                let resized = CameraResizeGeometry.resizedFace(face, from: start, to: pointer, within: display)
                assertRect(resized, equals: CGRect(x: -diameter / 2, y: -diameter / 2,
                                                  width: diameter, height: diameter))
            }
        }
    }

    func testTangentialMovementDoesNotChangeDiameterOrCenter() {
        for direction in directions {
            let start = CGPoint(x: direction.x * 110, y: direction.y * 110)
            let pointer = CGPoint(x: start.x - direction.y * 80, y: start.y + direction.x * 80)
            assertRect(CameraResizeGeometry.resizedFace(face, from: start, to: pointer, within: display), equals: face)
        }
    }

    func testRadialProjectionIgnoresTangentialPartOfDiagonalDrag() {
        let component = 1 / CGFloat(2).squareRoot()
        let start = CGPoint(x: 110 * component, y: 110 * component)
        let pointer = CGPoint(x: start.x + (25 - 70) * component,
                              y: start.y + (25 + 70) * component)
        assertRect(CameraResizeGeometry.resizedFace(face, from: start, to: pointer, within: display),
                   equals: CGRect(x: -135, y: -135, width: 270, height: 270))
    }

    func testDiameterLimitsAndReversalsAlwaysUseInitialFrameAndPointer() {
        let start = CGPoint(x: 110, y: 0)
        let updates: [(CGFloat, CGFloat)] = [(70, 360), (200, 360), (69, 358), (0, 220),
                                             (-50, 150), (-35, 150), (-200, 150), (-34, 152), (0, 220)]
        for (delta, expectedDiameter) in updates {
            let resized = CameraResizeGeometry.resizedFace(face, from: start,
                                                           to: CGPoint(x: start.x + delta, y: 0), within: display)
            XCTAssertEqual(resized.width, expectedDiameter, accuracy: 0.000_001)
            XCTAssertEqual(resized.height, expectedDiameter, accuracy: 0.000_001)
            XCTAssertEqual(resized.midX, 0, accuracy: 0.000_001)
            XCTAssertEqual(resized.midY, 0, accuracy: 0.000_001)
        }
    }

    func testCenterStaysFixedUntilCompleteArtworkRequiresTranslation() {
        let selectedDisplay = CGRect(x: -900, y: -400, width: 1000, height: 800)
        let initialFace = CGRect(x: -205, y: -110, width: 220, height: 220)
        let start = CGPoint(x: initialFace.maxX, y: initialFace.midY)
        let withinBounds = CameraResizeGeometry.resizedFace(initialFace, from: start,
                                                           to: CGPoint(x: start.x + 20, y: start.y),
                                                           within: selectedDisplay)
        XCTAssertEqual(withinBounds.width, 260, accuracy: 0.000_001)
        XCTAssertEqual(withinBounds.midX, initialFace.midX, accuracy: 0.000_001)
        XCTAssertEqual(withinBounds.midY, initialFace.midY, accuracy: 0.000_001)

        let clamped = CameraResizeGeometry.resizedFace(initialFace, from: start,
                                                      to: CGPoint(x: start.x + 70, y: start.y),
                                                      within: selectedDisplay)
        let outer = AudioReactiveRingGeometry.outerFrame(for: clamped)
        XCTAssertEqual(clamped.width, 360, accuracy: 0.000_001)
        XCTAssertEqual(outer.maxX, selectedDisplay.maxX - 1, accuracy: 0.000_001)
        XCTAssertLessThan(clamped.midX, initialFace.midX)
        XCTAssertEqual(clamped.midY, initialFace.midY, accuracy: 0.000_001)
        assertRect(CameraResizeGeometry.resizedFace(initialFace, from: start, to: start,
                                                    within: selectedDisplay), equals: initialFace)
    }

    func testFittingClampsDiameterAroundProposedCenterBeforeArtworkPlacement() {
        let cases: [(CGFloat, CGFloat)] = [(80, 150), (220, 220), (500, 360)]
        for (requested, expected) in cases {
            let proposed = CGRect(x: 100 - requested / 2, y: -50 - requested / 2,
                                  width: requested, height: requested)
            let fitted = CameraResizeGeometry.fittedFace(proposed, within: display)
            XCTAssertEqual(fitted.width, expected, accuracy: 0.000_001)
            XCTAssertEqual(fitted.height, expected, accuracy: 0.000_001)
            XCTAssertEqual(fitted.midX, 100, accuracy: 0.000_001)
            XCTAssertEqual(fitted.midY, -50, accuracy: 0.000_001)
        }
    }

    func testNegativeOriginDisplayClampsWholeScaledArtworkAtEveryCorner() {
        let selectedDisplay = CGRect(x: -1920, y: -200, width: 1920, height: 1080)
        for diameter in [CGFloat(150), 220, 360] {
            for x in [CGFloat(-10_000), 10_000] {
                for y in [CGFloat(-10_000), 10_000] {
                    let fitted = CameraResizeGeometry.fittedFace(CGRect(x: x, y: y, width: diameter, height: diameter),
                                                                within: selectedDisplay)
                    let outer = AudioReactiveRingGeometry.outerFrame(for: fitted)
                    let padding = 39 * diameter / 220
                    XCTAssertEqual(fitted.width, diameter, accuracy: 0.000_001)
                    XCTAssertEqual(outer.minX, x < 0 ? selectedDisplay.minX + 1
                        : selectedDisplay.maxX - 1 - diameter - 2 * padding, accuracy: 0.000_001)
                    XCTAssertEqual(outer.minY, y < 0 ? selectedDisplay.minY + 1
                        : selectedDisplay.maxY - 1 - diameter - 2 * padding, accuracy: 0.000_001)
                    assertContainsArtwork(fitted, within: selectedDisplay.insetBy(dx: 1, dy: 1))
                }
            }
        }
    }

    func testTinyDisplaysFitCompleteArtworkBelowMinimumWithoutDistortingCircle() {
        for selectedDisplay in [CGRect(x: -79, y: -60, width: 79, height: 60),
                                CGRect(x: -30, y: 100, width: 30, height: 300),
                                CGRect(x: 10, y: -40, width: 300, height: 40),
                                CGRect(x: -2, y: 10, width: 1, height: 1)] {
            let fitted = CameraResizeGeometry.fittedFace(CGRect(x: 50, y: 100, width: 360, height: 360),
                                                        within: selectedDisplay)
            let available = CGRect(x: selectedDisplay.minX + (selectedDisplay.width > 2 ? 1 : 0),
                                   y: selectedDisplay.minY + (selectedDisplay.height > 2 ? 1 : 0),
                                   width: selectedDisplay.width - (selectedDisplay.width > 2 ? 2 : 0),
                                   height: selectedDisplay.height - (selectedDisplay.height > 2 ? 2 : 0))
            XCTAssertGreaterThan(fitted.width, 0)
            XCTAssertLessThan(fitted.width, CameraResizeGeometry.minimumDiameter)
            XCTAssertEqual(fitted.width, fitted.height, accuracy: 0.000_001)
            XCTAssertEqual(fitted.width, min(available.width, available.height) * 220 / 298, accuracy: 0.000_001)
            assertContainsArtwork(fitted, within: available)
        }
    }

    func testDisplayLimitedResizeCanReverseBackToInitialSize() {
        let selectedDisplay = CGRect(x: -200, y: -180, width: 400, height: 360)
        let start = CGPoint(x: 110, y: 0)
        let maximumFit = CameraResizeGeometry.resizedFace(face, from: start,
                                                         to: CGPoint(x: 310, y: 0), within: selectedDisplay)
        XCTAssertEqual(maximumFit.width, 358 * 220 / 298, accuracy: 0.000_001)
        XCTAssertEqual(maximumFit.midX, face.midX, accuracy: 0.000_001)
        XCTAssertEqual(maximumFit.midY, face.midY, accuracy: 0.000_001)
        assertContainsArtwork(maximumFit, within: selectedDisplay.insetBy(dx: 1, dy: 1))
        assertRect(CameraResizeGeometry.resizedFace(face, from: start, to: start, within: selectedDisplay), equals: face)
        let inward = CameraResizeGeometry.resizedFace(face, from: start, to: CGPoint(x: 100, y: 0), within: selectedDisplay)
        assertRect(inward, equals: CGRect(x: -100, y: -100, width: 200, height: 200))
    }

    func testInvalidFacesDisableInteractionAndProduceZeroGeometry() {
        let invalidFaces = [CGRect.zero, .null, .infinite,
                            CGRect(x: 0, y: 0, width: 220, height: 100),
                            CGRect(x: 0, y: 0, width: -220, height: -220),
                            CGRect(x: CGFloat.nan, y: 0, width: 220, height: 220),
                            CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 220)]
        for invalid in invalidFaces {
            XCTAssertNil(CameraResizeGeometry.region(at: .zero, face: invalid))
            XCTAssertEqual(CameraResizeGeometry.fittedFace(invalid, within: display), .zero)
            XCTAssertEqual(CameraResizeGeometry.resizedFace(invalid, from: CGPoint(x: 110, y: 0),
                                                           to: CGPoint(x: 120, y: 0), within: display), .zero)
        }
    }

    func testInvalidPointersDisplaysAndBandWidthsAreRejected() {
        let start = CGPoint(x: 110, y: 0)
        for invalid in [CGPoint(x: CGFloat.nan, y: 0), CGPoint(x: 0, y: CGFloat.infinity)] {
            XCTAssertNil(CameraResizeGeometry.region(at: invalid, face: face))
            XCTAssertEqual(CameraResizeGeometry.resizedFace(face, from: invalid, to: start, within: display), .zero)
            XCTAssertEqual(CameraResizeGeometry.resizedFace(face, from: start, to: invalid, within: display), .zero)
        }
        XCTAssertEqual(CameraResizeGeometry.resizedFace(face, from: .zero, to: start, within: display), .zero)
        for invalid in [CGRect.zero, .null, .infinite,
                        CGRect(x: 0, y: 0, width: -100, height: 100),
                        CGRect(x: CGFloat.nan, y: 0, width: 100, height: 100)] {
            XCTAssertEqual(CameraResizeGeometry.fittedFace(face, within: invalid), .zero)
            XCTAssertEqual(CameraResizeGeometry.resizedFace(face, from: start, to: start, within: invalid), .zero)
        }
        for invalid in [CGFloat.nan, .infinity, -1] {
            XCTAssertNil(CameraResizeGeometry.region(at: start, face: face, edgeWidth: invalid))
        }
    }

    private var directions: [CGPoint] {
        let diagonal = 1 / CGFloat(2).squareRoot()
        return [CGPoint(x: 1, y: 0), CGPoint(x: -1, y: 0), CGPoint(x: 0, y: 1), CGPoint(x: 0, y: -1),
                CGPoint(x: diagonal, y: diagonal), CGPoint(x: -diagonal, y: diagonal),
                CGPoint(x: diagonal, y: -diagonal), CGPoint(x: -diagonal, y: -diagonal)]
    }

    private func assertContainsArtwork(_ face: CGRect, within bounds: CGRect,
                                       file: StaticString = #filePath, line: UInt = #line) {
        let outer = AudioReactiveRingGeometry.outerFrame(for: face)
        XCTAssertTrue(bounds.insetBy(dx: -0.000_001, dy: -0.000_001).contains(outer), file: file, line: line)
    }

    private func assertRect(_ actual: CGRect, equals expected: CGRect,
                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.minX, expected.minX, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(actual.minY, expected.minY, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(actual.width, expected.width, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(actual.height, expected.height, accuracy: 0.000_001, file: file, line: line)
    }
}
