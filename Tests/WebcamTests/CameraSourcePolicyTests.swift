import XCTest
@testable import Horus

final class CameraSourcePolicyTests: XCTestCase {
    func testScreenOnlyRecordingDoesNotRequireAReadyCamera() {
        XCTAssertTrue(CameraSourcePolicy.isReadyForRecording(enabled: false, running: false))
        XCTAssertTrue(CameraSourcePolicy.isReadyForRecording(enabled: false, running: true))
        XCTAssertFalse(CameraSourcePolicy.isReadyForRecording(enabled: true, running: false))
        XCTAssertTrue(CameraSourcePolicy.isReadyForRecording(enabled: true, running: true))
    }

    func testOverlayRequiresEnabledReadyCameraAndActualRecording() {
        XCTAssertFalse(CameraSourcePolicy.showsOverlay(enabled: true, running: true, recording: false),
            "The idle camera preview must not create a desktop bubble.")
        XCTAssertFalse(CameraSourcePolicy.showsOverlay(enabled: false, running: true, recording: true),
            "Off must hide even a frame that remains ready while the camera session stops.")
        XCTAssertFalse(CameraSourcePolicy.showsOverlay(enabled: true, running: false, recording: true),
            "Live On must wait for the camera to become ready.")
        XCTAssertTrue(CameraSourcePolicy.showsOverlay(enabled: true, running: true, recording: true))
    }

    func testOffInvalidatesPendingEnableEvenIfItsStartupCompletesLater() {
        var policy = CameraSourcePolicy()
        let request = policy.beginEnable()
        XCTAssertTrue(policy.acceptsCompletion(request, enabled: true))
        policy.invalidate()
        XCTAssertFalse(policy.acceptsCompletion(request, enabled: false))
        XCTAssertFalse(policy.acceptsCompletion(request, enabled: true),
            "Turning On again must not revive a previous camera start.")
    }

    func testOnlyNewestEnableCanReopenTheCameraGate() {
        var policy = CameraSourcePolicy()
        let previous = policy.beginEnable()
        let current = policy.beginEnable()
        XCTAssertFalse(policy.acceptsCompletion(previous, enabled: true))
        XCTAssertTrue(policy.acceptsCompletion(current, enabled: true))
        XCTAssertFalse(policy.acceptsCompletion(current, enabled: false))
    }

    func testStopInvalidatesPendingEnableWithoutChangingOnPreference() {
        var policy = CameraSourcePolicy()
        let interrupted = policy.beginEnable()
        policy.invalidate()
        XCTAssertFalse(policy.acceptsCompletion(interrupted, enabled: true))
        let previewAfterStop = policy.beginEnable()
        XCTAssertTrue(policy.acceptsCompletion(previewAfterStop, enabled: true))
        XCTAssertFalse(policy.acceptsCompletion(interrupted, enabled: true))
    }
}
