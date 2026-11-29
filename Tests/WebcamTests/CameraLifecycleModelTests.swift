import AVFoundation
import CoreVideo
import XCTest
@testable import Horus

@MainActor
final class CameraLifecycleModelTests: XCTestCase {
    func testCanceledPermissionPreparationNeverPromptsOrConfiguresCamera() async {
        let permission = AVCaptureDevice.authorizationStatus(for: .video)
        let camera = CameraService()
        defer { camera.stop() }
        let task = Task { await camera.requestPermissionIfNeeded() }
        task.cancel()

        let authorized = await task.value
        XCTAssertFalse(authorized)
        XCTAssertNil(camera.errorMessage)
        XCTAssertFalse(camera.isStarting)
        XCTAssertFalse(camera.isRunning)
        XCTAssertTrue(camera.session.inputs.isEmpty)
        XCTAssertTrue(camera.session.outputs.isEmpty)
        XCTAssertEqual(AVCaptureDevice.authorizationStatus(for: .video), permission)
    }

    func testIdleOnOffOnOnlyChangesPreference() {
        let permission = AVCaptureDevice.authorizationStatus(for: .video)
        let model = AppModel()
        defer { model.shutdown() }

        for enabled in [true, false, true, false, true] {
            model.setCameraEnabled(enabled)
            XCTAssertEqual(model.cameraEnabled, enabled)
            XCTAssertFalse(model.updatingCamera, "Idle On must not schedule an enable task.")
            XCTAssertFalse(model.camera.isStarting)
            XCTAssertFalse(model.camera.isRunning)
            XCTAssertTrue(model.camera.session.inputs.isEmpty)
            XCTAssertTrue(model.camera.session.outputs.isEmpty)
            XCTAssertEqual(model.engine.state, .idle)
            XCTAssertEqual(AVCaptureDevice.authorizationStatus(for: .video), permission)
        }
        model.activateCamera()
        XCTAssertTrue(model.cameraEnabled)
        XCTAssertFalse(model.updatingCamera)
        XCTAssertFalse(model.camera.isStarting)
        XCTAssertFalse(model.camera.isRunning)
    }

    func testMovingAndResizingEnabledPlaceholderLeavesCameraClosed() {
        let permission = AVCaptureDevice.authorizationStatus(for: .video)
        let model = AppModel()
        defer { model.shutdown() }
        model.setCameraEnabled(false)
        model.setCameraEnabled(true)
        model.moveCamera(to: CGPoint(x: 0.25, y: 0.75))
        let displayFrame = model.selectedDisplay?.frame ?? CGRect(x: 0, y: 0, width: 1920, height: 1080)
        model.resizeCamera(to: CGRect(x: displayFrame.midX - 60, y: displayFrame.midY - 60,
                                     width: 120, height: 120))

        XCTAssertEqual(model.cameraDiameter, 150, accuracy: 0.000_001)
        XCTAssertTrue(model.cameraEnabled)
        XCTAssertFalse(model.updatingCamera)
        XCTAssertFalse(model.camera.isStarting)
        XCTAssertFalse(model.camera.isRunning)
        XCTAssertTrue(model.camera.session.inputs.isEmpty)
        XCTAssertTrue(model.camera.session.outputs.isEmpty)
        XCTAssertEqual(model.engine.state, .idle)
        XCTAssertEqual(AVCaptureDevice.authorizationStatus(for: .video), permission)
    }

    func testCaptureStopReleasesFrameWithoutChangingOnPreference() throws {
        let model = AppModel()
        defer { model.shutdown() }
        model.setCameraEnabled(true)
        var frame: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, 2, 2, kCVPixelFormatType_32BGRA,
            nil, &frame), kCVReturnSuccess)
        model.camera.installFrameForTesting(try XCTUnwrap(frame))
        XCTAssertNotNil(model.camera.latestPixelBuffer())

        model.engine.onCaptureStopped?()

        XCTAssertNil(model.camera.latestPixelBuffer())
        XCTAssertTrue(model.cameraEnabled, "Stop must retain the user's next-recording preference.")
        XCTAssertFalse(model.updatingCamera)
        XCTAssertFalse(model.camera.isStarting)
        XCTAssertFalse(model.camera.isRunning)
    }
}
