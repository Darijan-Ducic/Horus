import CoreGraphics
import XCTest
@testable import Horus

final class AudioReactiveRingGeometryTests: XCTestCase {
    private let face = CGRect(x: 35, y: 48, width: 220, height: 220)

    func testPaddingPreservesFaceSizeAndRoundTripsAtEveryScale() {
        for scale in [CGFloat(0.2), 0.5, 1, 2] {
            let original = CGRect(x: -400, y: 37, width: 220 * scale, height: 220 * scale)
            let outer = AudioReactiveRingGeometry.outerFrame(for: original)
            XCTAssertEqual(outer.width, 264 * scale, accuracy: 0.000_001)
            XCTAssertEqual(outer.midX, original.midX, accuracy: 0.000_001)
            XCTAssertEqual(outer.midY, original.midY, accuracy: 0.000_001)
            assertRect(AudioReactiveRingGeometry.faceFrame(for: outer), equals: original)
        }
        let rectangular = CGRect(x: 3, y: 7, width: 320, height: 180)
        assertRect(AudioReactiveRingGeometry.faceFrame(for:
            AudioReactiveRingGeometry.outerFrame(for: rectangular)), equals: rectangular)
    }

    func testSilenceIsEightyStationaryShortStrokesOutsideTheCamera() {
        let first = AudioReactiveRingGeometry.path(around: face, level: 0, hostTime: 1)
        let later = AudioReactiveRingGeometry.path(around: face, level: 0, hostTime: 40)
        XCTAssertEqual(first, later)
        assertRect(first.boundingBoxOfPath, equals: face.insetBy(dx: -5.92, dy: -5.92))
        let strokes = segments(first)
        XCTAssertEqual(strokes.count, 80)
        XCTAssertEqual(AudioReactiveRingGeometry.strokeWidth, 0.82)
        for (start, end) in strokes {
            XCTAssertEqual(hypot(start.x - face.midX, start.y - face.midY), 115.5, accuracy: 0.000_001)
            XCTAssertEqual(hypot(end.x - start.x, end.y - start.y), 0.42, accuracy: 0.000_001)
        }
        let stroked = first.copy(strokingWithWidth: AudioReactiveRingGeometry.strokeWidth,
                                 lineCap: .round, lineJoin: .round, miterLimit: 1)
        XCTAssertFalse(stroked.contains(CGPoint(x: face.midX, y: face.midY)))
        XCTAssertFalse(stroked.contains(CGPoint(x: face.maxX + 3, y: face.midY)),
                       "The approved gap must separate the line artwork from the face")
        XCTAssertTrue(stroked.contains(CGPoint(x: face.maxX + 5.7, y: face.midY)))
    }

    func testSpeakingStrokesAreDeterministicAndFitTheirPaddingAtEveryScale() {
        for scale in [CGFloat(0.2), 0.5, 1, 2] {
            let scaledFace = CGRect(x: -400, y: 37, width: 220 * scale, height: 220 * scale)
            let expectedBounds = scaledFace.insetBy(dx: -21.5 * scale, dy: -21.5 * scale)
            for time in stride(from: 0.0, through: 20.0, by: 0.37) {
                let path = AudioReactiveRingGeometry.path(around: scaledFace, level: 1, hostTime: time)
                XCTAssertEqual(path, AudioReactiveRingGeometry.path(around: scaledFace, level: 1, hostTime: time))
                XCTAssertEqual(segments(path).count, 80)
                XCTAssertTrue(expectedBounds.contains(path.boundingBoxOfPath))
                let strokeBounds = path.boundingBoxOfPath.insetBy(
                    dx: -AudioReactiveRingGeometry.strokeWidth * scale / 2,
                    dy: -AudioReactiveRingGeometry.strokeWidth * scale / 2)
                XCTAssertTrue(AudioReactiveRingGeometry.outerFrame(for: scaledFace).contains(strokeBounds))
            }
        }
    }

    func testVoiceLengthensLinesWithoutMovingTheirRootsAndTimeChangesTheirLengths() {
        let quiet = AudioReactiveRingGeometry.path(around: face, level: 0, hostTime: 2)
        let speaking = AudioReactiveRingGeometry.path(around: face, level: 1, hostTime: 2)
        let later = AudioReactiveRingGeometry.path(around: face, level: 1, hostTime: 3)
        XCTAssertGreaterThan(speaking.boundingBoxOfPath.width, quiet.boundingBoxOfPath.width + 3)
        XCTAssertNotEqual(speaking, later)
        let low = segments(AudioReactiveRingGeometry.path(around: face, level: 0.2, hostTime: 2))
        let high = segments(speaking)
        XCTAssertEqual(low.count, high.count)
        for ((lowStart, lowEnd), (highStart, highEnd)) in zip(low, high) {
            XCTAssertEqual(lowStart, highStart)
            let lowLength = hypot(lowEnd.x - lowStart.x, lowEnd.y - lowStart.y)
            let highLength = hypot(highEnd.x - highStart.x, highEnd.y - highStart.y)
            XCTAssertLessThan(lowLength, highLength)
            XCTAssertLessThanOrEqual(highLength, 16)
            // Straight radial lines have no tangential component as their length changes.
            let rootX = highStart.x - face.midX, rootY = highStart.y - face.midY
            let lineX = highEnd.x - highStart.x, lineY = highEnd.y - highStart.y
            XCTAssertEqual(rootX * lineY - rootY * lineX, 0, accuracy: 0.000_001)
        }
    }

    func testInvalidInputsStayFiniteAndOutOfRangeLevelsAreClamped() {
        let quiet = AudioReactiveRingGeometry.path(around: face, level: 0, hostTime: 0)
        XCTAssertEqual(quiet, AudioReactiveRingGeometry.path(around: face, level: .nan, hostTime: .nan))
        XCTAssertEqual(quiet, AudioReactiveRingGeometry.path(around: face, level: -10, hostTime: 0))
        XCTAssertEqual(AudioReactiveRingGeometry.path(around: face, level: 1, hostTime: 0),
                       AudioReactiveRingGeometry.path(around: face, level: 10, hostTime: .infinity))
        let longUptime = AudioReactiveRingGeometry.path(around: face, level: 1, hostTime: Double.greatestFiniteMagnitude)
        XCTAssertTrue(vertices(longUptime).allSatisfy { $0.x.isFinite && $0.y.isFinite })
        XCTAssertTrue(AudioReactiveRingGeometry.path(around: .zero, level: 1, hostTime: 0).isEmpty)
        XCTAssertEqual(AudioReactiveRingGeometry.outerFrame(for: .null), .zero)
        XCTAssertEqual(AudioReactiveRingGeometry.faceFrame(for: .infinite), .zero)
    }

    private func segments(_ path: CGPath) -> [(CGPoint, CGPoint)] {
        var strokes: [(CGPoint, CGPoint)] = []
        var start: CGPoint?
        path.applyWithBlock { element in
            switch element.pointee.type {
            case .moveToPoint:
                XCTAssertNil(start, "Each line must finish before the next one starts")
                start = element.pointee.points[0]
            case .addLineToPoint:
                guard let origin = start else { return XCTFail("Every line needs a separate root") }
                strokes.append((origin, element.pointee.points[0]))
                start = nil
            default:
                XCTFail("Clean Signal must contain only open, straight line segments")
            }
        }
        XCTAssertNil(start)
        return strokes
    }

    private func vertices(_ path: CGPath) -> [CGPoint] {
        var points: [CGPoint] = []
        path.applyWithBlock { element in
            switch element.pointee.type {
            case .moveToPoint, .addLineToPoint: points.append(element.pointee.points[0])
            default: break
            }
        }
        return points
    }

    private func assertRect(_ actual: CGRect, equals expected: CGRect,
                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.minX, expected.minX, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(actual.minY, expected.minY, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(actual.width, expected.width, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(actual.height, expected.height, accuracy: 0.000_001, file: file, line: line)
    }
}
