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

    func testSilenceIsAnUnmovingThinRingWithAClearCameraCenter() {
        let first = AudioReactiveRingGeometry.path(around: face, level: 0, hostTime: 1)
        let later = AudioReactiveRingGeometry.path(around: face, level: 0, hostTime: 40)
        XCTAssertEqual(first, later)
        assertRect(first.boundingBoxOfPath, equals: face.insetBy(dx: -0.8, dy: -0.8))
        XCTAssertFalse(first.contains(CGPoint(x: face.midX, y: face.midY), using: .evenOdd))
        XCTAssertTrue(first.contains(CGPoint(x: face.maxX + 0.4, y: face.midY), using: .evenOdd))
    }

    func testSpeakingCrownIsDeterministicAndRemainsInsideReservedPadding() {
        let expectedBounds = face.insetBy(dx: -20.5, dy: -20.5)
        for time in stride(from: 0.0, through: 20.0, by: 0.37) {
            let path = AudioReactiveRingGeometry.path(around: face, level: 1, hostTime: time)
            XCTAssertEqual(path, AudioReactiveRingGeometry.path(around: face, level: 1, hostTime: time))
            XCTAssertTrue(expectedBounds.contains(path.boundingBoxOfPath))
            XCTAssertFalse(path.contains(CGPoint(x: face.midX, y: face.midY), using: .evenOdd))
            let haloBounds = path.boundingBoxOfPath.insetBy(dx: -0.65, dy: -0.65)
            XCTAssertTrue(AudioReactiveRingGeometry.outerFrame(for: face).contains(haloBounds))
        }
    }

    func testVoiceOpensSpikesAndTimeChangesTheirHeights() {
        let quiet = AudioReactiveRingGeometry.path(around: face, level: 0, hostTime: 2)
        let speaking = AudioReactiveRingGeometry.path(around: face, level: 1, hostTime: 2)
        let later = AudioReactiveRingGeometry.path(around: face, level: 1, hostTime: 3)
        XCTAssertGreaterThan(speaking.boundingBoxOfPath.width, quiet.boundingBoxOfPath.width + 3)
        XCTAssertNotEqual(speaking, later)
        let low = vertices(AudioReactiveRingGeometry.path(around: face, level: 0.2, hostTime: 2))
        let high = vertices(speaking)
        XCTAssertEqual(low.count, high.count)
        for (lowPoint, highPoint) in zip(low, high) {
            let lowRadius = hypot(lowPoint.x - face.midX, lowPoint.y - face.midY)
            let highRadius = hypot(highPoint.x - face.midX, highPoint.y - face.midY)
            XCTAssertLessThanOrEqual(lowRadius, highRadius + 0.000_001)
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
