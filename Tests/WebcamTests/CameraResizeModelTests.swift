import AVFoundation
import XCTest
@testable import Horus

@MainActor
final class CameraResizeModelTests: XCTestCase {
    func testResizingSharesTheDiameterAndAnchorWithoutStartingCapture() throws {
        let permission = AVCaptureDevice.authorizationStatus(for: .video)
        let model = AppModel()
        defer { model.shutdown() }
        let display = try XCTUnwrap(model.selectedDisplay)
        XCTAssertEqual(model.cameraDiameter, 220)
        let sizes: [(requested: CGFloat, expected: CGFloat)] = [(120, 150), (150, 150), (360, 360), (220, 220)]
        for (diameter, expected) in sizes {
            let proposed = CGRect(x: display.frame.midX - diameter / 2,
                                  y: display.frame.midY - diameter / 2,
                                  width: diameter, height: diameter)
            model.resizeCamera(to: proposed)
            XCTAssertEqual(model.cameraDiameter, expected, accuracy: 0.000_001)
            XCTAssertEqual(model.cameraPanelSize.width, expected, accuracy: 0.000_001)
            XCTAssertEqual(model.cameraPanelSize.height, expected, accuracy: 0.000_001)
            let actual = CameraPlacementGeometry.frame(size: model.cameraPanelSize,
                anchor: model.cameraPlacement, within: display.frame)
            XCTAssertEqual(actual.midX, proposed.midX, accuracy: 0.000_001)
            XCTAssertEqual(actual.midY, proposed.midY, accuracy: 0.000_001)
        }
        XCTAssertFalse(model.camera.isRunning)
        XCTAssertFalse(model.camera.isStarting)
        XCTAssertFalse(model.updatingCamera)
        XCTAssertTrue(model.camera.session.inputs.isEmpty)
        XCTAssertTrue(model.camera.session.outputs.isEmpty)
        XCTAssertEqual(model.engine.state, .idle)
        XCTAssertEqual(AVCaptureDevice.authorizationStatus(for: .video), permission)
    }

    func testInvalidFramesAndCameraOffCannotChangeTheSize() {
        let model = AppModel()
        defer { model.shutdown() }
        for invalid in [CGRect.zero, .null, .infinite,
                        CGRect(x: 0, y: 0, width: 120, height: 180)] {
            model.resizeCamera(to: invalid)
            XCTAssertEqual(model.cameraDiameter, 220)
        }
        model.setCameraEnabled(false)
        model.resizeCamera(to: CGRect(x: 50, y: 50, width: 360, height: 360))
        XCTAssertEqual(model.cameraDiameter, 220)
        XCTAssertFalse(model.camera.isRunning)
        XCTAssertEqual(model.engine.state, .idle)
    }
}
