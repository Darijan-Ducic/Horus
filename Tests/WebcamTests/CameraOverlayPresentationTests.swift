import AppKit
import XCTest
@testable import Horus

@MainActor
final class CameraOverlayPresentationTests: XCTestCase {
    func testRecordingOverlayJoinsOtherApplicationsWindowSets() {
        _ = NSApplication.shared
        let panel = OverlayController.makePanel()
        defer { panel.close() }

        XCTAssertTrue(panel.collectionBehavior.contains(.canJoinAllApplications),
            "Recording overlays must remain with the foreground app when Horus is inactive.")
        XCTAssertFalse(panel.collectionBehavior.contains(.primary))
        XCTAssertFalse(panel.collectionBehavior.contains(.auxiliary))
    }

    func testRecordingOverlayPreservesNonactivatingFloatingPresentation() {
        _ = NSApplication.shared
        let panel = OverlayController.makePanel()
        defer { panel.close() }

        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertEqual(panel.level, .floating)
        XCTAssertFalse(panel.hidesOnDeactivate)
        XCTAssertTrue(panel.collectionBehavior.contains(.canJoinAllSpaces))
        XCTAssertTrue(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        XCTAssertFalse(panel.isOpaque)
        XCTAssertEqual(panel.backgroundColor, .clear)
        XCTAssertTrue(panel.hasShadow)
        XCTAssertFalse(panel.isReleasedWhenClosed)
        XCTAssertFalse(panel.isVisible, "Creating an overlay must not present it before recording.")
    }
}
