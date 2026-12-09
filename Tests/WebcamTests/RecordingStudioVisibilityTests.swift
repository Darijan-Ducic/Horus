import AppKit
import AVFoundation
import XCTest
@testable import Horus

@MainActor
final class RecordingStudioVisibilityTests: XCTestCase {
    func testFinishingRecordingKeepsStudioClosedAndStoresSavedURL() throws {
        let model = AppModel()
        defer { model.shutdown() }
        model.reopenStudio = { XCTFail("Saving a recording must not reopen Studio.") }
        let url = URL(fileURLWithPath: "/tmp/Horus-test-recording.mp4")

        let onFinished = try XCTUnwrap(model.engine.onFinished)
        onFinished(url)

        XCTAssertEqual(model.savedURL, url)
    }

    func testRecordHidesStudioSynchronouslyAndImmediateStopRestoresSameWindowAndPreferences() async throws {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: CGRect(x: -10_000, y: -10_000, width: 380, height: 405),
                              styleMask: [.titled, .closable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.identifier = NSUserInterfaceItemIdentifier("studio")
        window.title = "Horus"
        window.orderFront(nil)
        let model = AppModel()
        defer { model.shutdown(); window.close() }
        guard !model.availableDisplays.isEmpty else { throw XCTSkip("A display is required for recording startup.") }
        model.setCameraEnabled(true)
        model.setMicrophoneEnabled(false)
        model.setSystemAudioEnabled(true)
        model.moveCamera(to: CGPoint(x: 0.25, y: 0.75))
        let cameraEnabled = model.cameraEnabled
        let microphoneEnabled = model.microphoneEnabled
        let systemAudioEnabled = model.systemAudioEnabled
        let cameraPlacement = model.cameraPlacement
        let cameraDiameter = model.cameraDiameter
        let displayID = model.selectedDisplay?.id
        let cameraPermission = AVCaptureDevice.authorizationStatus(for: .video)
        let microphonePermission = AVCaptureDevice.authorizationStatus(for: .audio)
        XCTAssertTrue(window.isVisible)

        model.startRecording()

        // These assertions run before yielding to the scheduled startup task.
        XCTAssertFalse(window.isVisible, "Record must hide Studio before scheduling permissions or countdown work.")
        XCTAssertFalse(window.isMiniaturized, "Studio should be hidden without a minimize animation.")
        XCTAssertTrue(model.preparing)
        XCTAssertNil(model.countdown)
        assertCaptureClosed(model)

        // Stop cancels the pending startup before its first suspension, keeping this test free of permission prompts.
        await model.stopRecording()

        XCTAssertTrue(NSApp.windows.contains { $0 === window })
        XCTAssertTrue(window.isVisible)
        XCTAssertFalse(window.isMiniaturized)
        XCTAssertFalse(model.preparing)
        XCTAssertNil(model.countdown)
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(model.cameraEnabled, cameraEnabled)
        XCTAssertEqual(model.microphoneEnabled, microphoneEnabled)
        XCTAssertEqual(model.systemAudioEnabled, systemAudioEnabled)
        XCTAssertEqual(model.cameraPlacement, cameraPlacement)
        XCTAssertEqual(model.cameraDiameter, cameraDiameter)
        XCTAssertEqual(model.selectedDisplay?.id, displayID)
        XCTAssertEqual(AVCaptureDevice.authorizationStatus(for: .video), cameraPermission)
        XCTAssertEqual(AVCaptureDevice.authorizationStatus(for: .audio), microphonePermission)
        assertCaptureClosed(model)
    }

    private func assertCaptureClosed(_ model: AppModel, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(model.engine.state, .idle, file: file, line: line)
        XCTAssertFalse(model.camera.isStarting, file: file, line: line)
        XCTAssertFalse(model.camera.isRunning, file: file, line: line)
        XCTAssertTrue(model.camera.session.inputs.isEmpty, file: file, line: line)
        XCTAssertTrue(model.camera.session.outputs.isEmpty, file: file, line: line)
        XCTAssertNil(model.camera.latestPixelBuffer(), file: file, line: line)
    }
}
