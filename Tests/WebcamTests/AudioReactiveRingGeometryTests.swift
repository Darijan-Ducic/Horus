import CoreGraphics
import XCTest
@testable import Horus

final class AudioReactiveRingGeometryTests: XCTestCase {
    private let face = CGRect(x: 35, y: 48, width: 220, height: 220)

    func testPaddingPreservesFaceSizeAndRoundTripsAtEveryScale() {
        for scale in [CGFloat(0.2), 0.5, 1, 2] {
            let original = CGRect(x: -400, y: 37, width: 220 * scale, height: 220 * scale)
            let outer = AudioReactiveRingGeometry.outerFrame(for: original)
            XCTAssertEqual(outer.width, 298 * scale, accuracy: 0.000_001)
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
            let expectedBounds = scaledFace.insetBy(dx: -37.5 * scale, dy: -37.5 * scale)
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
            XCTAssertLessThanOrEqual(highLength, 32)
            // Straight radial lines have no tangential component as their length changes.
            let rootX = highStart.x - face.midX, rootY = highStart.y - face.midY
            let lineX = highEnd.x - highStart.x, lineY = highEnd.y - highStart.y
            XCTAssertEqual(rootX * lineY - rootY * lineX, 0, accuracy: 0.000_001)
        }
    }

    func testFullVoiceDoublesThePreviousMaximumLengthsWithoutMovingAnyRoots() {
        // Frozen pre-doubling lengths at time 2.1 cover distinct parts of the waveform.
        let previousLengths: [Int: CGFloat] = [
            0: 12.574802923052, 21: 14.195156975283,
            40: 4.897012968777, 60: 4.590116786518,
        ]
        XCTAssertEqual(AudioReactiveRingGeometry.padding, 39)
        XCTAssertEqual(AudioReactiveRingGeometry.maximumOutset, 37.5)
        for scale in [CGFloat(0.2), 0.5, 1, 2] {
            let scaledFace = CGRect(x: -400, y: 37, width: 220 * scale, height: 220 * scale)
            let quiet = segments(AudioReactiveRingGeometry.path(around: scaledFace, level: 0, hostTime: 2.1))
            let maximum = segments(AudioReactiveRingGeometry.path(around: scaledFace, level: 1, hostTime: 2.1))
            XCTAssertEqual(quiet.count, 80)
            XCTAssertEqual(maximum.count, 80)
            for (index, (quietStroke, speakingStroke)) in zip(quiet, maximum).enumerated() {
                XCTAssertEqual(quietStroke.0, speakingStroke.0)
                XCTAssertEqual(length(of: quietStroke), 0.42 * scale, accuracy: 0.000_001)
                XCTAssertEqual(hypot(speakingStroke.0.x - scaledFace.midX,
                                     speakingStroke.0.y - scaledFace.midY),
                               115.5 * scale, accuracy: 0.000_001)
                XCTAssertGreaterThanOrEqual(length(of: speakingStroke), 6 * scale)
                XCTAssertLessThanOrEqual(length(of: speakingStroke), 32 * scale)
                if let previousLength = previousLengths[index] {
                    XCTAssertEqual(length(of: speakingStroke), 2 * previousLength * scale,
                                   accuracy: 0.000_001, "Spoke \(index) must double at maximum voice")
                }
            }
            XCTAssertEqual(maximum.map { length(of: $0) }.max() ?? 0,
                           2 * 14.195156975283 * scale, accuracy: 0.000_001)
        }
    }

    func testPartialVoiceInterpolatesFromQuietTowardTheDoubledMaximum() {
        let maximum = segments(AudioReactiveRingGeometry.path(around: face, level: 1, hostTime: 2.1))
        for level in [0.01, 0.2, 0.7] {
            let partial = segments(AudioReactiveRingGeometry.path(around: face, level: level, hostTime: 2.1))
            XCTAssertEqual(partial.count, maximum.count)
            for (partialStroke, maximumStroke) in zip(partial, maximum) {
                XCTAssertEqual(partialStroke.0, maximumStroke.0)
                let expected = 0.42 + CGFloat(pow(level, 0.7)) * (length(of: maximumStroke) - 0.42)
                XCTAssertEqual(length(of: partialStroke), expected, accuracy: 0.000_001)
            }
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

    private func length(of stroke: (CGPoint, CGPoint)) -> CGFloat {
        hypot(stroke.1.x - stroke.0.x, stroke.1.y - stroke.0.y)
    }

    private func assertRect(_ actual: CGRect, equals expected: CGRect,
                            file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.minX, expected.minX, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(actual.minY, expected.minY, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(actual.width, expected.width, accuracy: 0.000_001, file: file, line: line)
        XCTAssertEqual(actual.height, expected.height, accuracy: 0.000_001, file: file, line: line)
    }
}
