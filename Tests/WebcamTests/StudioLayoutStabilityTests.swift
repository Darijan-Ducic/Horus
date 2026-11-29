import AppKit
import AVFoundation
import SwiftUI
import XCTest
@testable import Horus

@MainActor
final class StudioLayoutStabilityTests: XCTestCase {
    func testSavingAndClearingRecordingPreservesPreviewAndWindowGeometry() throws {
        _ = NSApplication.shared
        let cameraPermission = AVCaptureDevice.authorizationStatus(for: .video)
        let microphonePermission = AVCaptureDevice.authorizationStatus(for: .audio)
        let model = AppModel()
        let host = NSHostingView(rootView: StudioView(model: model, camera: model.camera, engine: model.engine))
        host.frame = CGRect(origin: .zero, size: StudioWindowPolicy.contentSize)
        let window = NSWindow(contentRect: CGRect(x: -10_000, y: -10_000,
                                                  width: 380, height: 405),
                              styleMask: [.titled, .closable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer {
            window.contentView = nil
            window.close()
            model.shutdown()
        }

        settle(host)
        let initialWindowFrame = window.frame
        let beforeRecording = try canvasFrame(in: host)

        // The writer's completion publishes this URL after Stop. No capture or
        // permission work is needed to exercise the actual Studio layout update.
        model.savedURL = URL(fileURLWithPath: "/tmp/Horus-layout-fixture.mov")
        settle(host)
        let afterSaving = try canvasFrame(in: host)
        XCTAssertEqual(afterSaving, beforeRecording, "Showing the saved recording moved or resized the preview")
        XCTAssertEqual(window.frame, initialWindowFrame)
        XCTAssertEqual(window.contentView?.frame.size, NSSize(width: 380, height: 405))

        // Record clears the previous URL before starting. The controls should
        // occupy the same positions whether the last recording is shown or not.
        model.savedURL = nil
        settle(host)
        XCTAssertEqual(try canvasFrame(in: host), afterSaving,
                       "Clearing the saved recording moved or resized the preview")
        XCTAssertEqual(window.frame, initialWindowFrame)
        XCTAssertEqual(window.contentView?.frame.size, NSSize(width: 380, height: 405))
        XCTAssertFalse(window.isVisible)
        XCTAssertFalse(model.camera.isStarting)
        XCTAssertFalse(model.camera.isRunning)
        XCTAssertTrue(model.camera.session.inputs.isEmpty)
        XCTAssertTrue(model.camera.session.outputs.isEmpty)
        XCTAssertEqual(model.engine.state, .idle)
        XCTAssertEqual(AVCaptureDevice.authorizationStatus(for: .video), cameraPermission)
        XCTAssertEqual(AVCaptureDevice.authorizationStatus(for: .audio), microphonePermission)
    }

    private func canvasFrame(in host: NSView) throws -> CGRect {
        let canvas = try XCTUnwrap(descendants(of: host).compactMap {
            $0 as? CameraPlacementCanvas.CanvasView
        }.first)
        XCTAssertGreaterThan(canvas.bounds.width, 0)
        XCTAssertGreaterThan(canvas.bounds.height, 0)
        return canvas.convert(canvas.bounds, to: host)
    }

    private func descendants(of view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants(of: $0) }
    }

    private func settle(_ host: NSView) {
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
    }
}
