import AppKit
import XCTest
@testable import Horus

@MainActor
final class StudioWindowPolicyTests: XCTestCase {
    func testPolicyLocksMovementResizeZoomAndFullScreenWithoutChangingWindowGeometry() {
        let window = makeWindow()
        defer { window.close() }
        window.isMovable = true
        window.isMovableByWindowBackground = true
        window.collectionBehavior = [.fullScreenPrimary, .fullScreenAllowsTiling, .moveToActiveSpace]
        let initialFrame = window.frame
        let initialContentSize = window.contentView!.frame.size

        StudioWindowPolicy.apply(to: window)

        assertLocked(window)
        XCTAssertTrue(window.collectionBehavior.contains(.moveToActiveSpace))
        XCTAssertEqual(window.frame, initialFrame)
        XCTAssertEqual(window.contentView!.frame.size, initialContentSize)
        XCTAssertEqual(StudioWindowPolicy.contentSize, NSSize(width: 380, height: 405))
    }

    func testPolicyPreservesCloseMinimizeAndExistingDelegateWhenAppliedRepeatedly() {
        let window = makeWindow()
        defer { window.close() }
        let delegate = WindowDelegate()
        window.delegate = delegate
        window.collectionBehavior = [.fullScreenAuxiliary, .fullScreenAllowsTiling]
        let closeButton = window.standardWindowButton(.closeButton)
        let minimizeButton = window.standardWindowButton(.miniaturizeButton)
        let closeWasEnabled = closeButton?.isEnabled
        let minimizeWasEnabled = minimizeButton?.isEnabled

        StudioWindowPolicy.apply(to: window)
        let firstStyle = window.styleMask
        let firstBehavior = window.collectionBehavior
        StudioWindowPolicy.apply(to: window)

        assertLocked(window)
        XCTAssertEqual(window.styleMask, firstStyle)
        XCTAssertEqual(window.collectionBehavior, firstBehavior)
        XCTAssertTrue(window.styleMask.contains(.closable))
        XCTAssertTrue(window.styleMask.contains(.miniaturizable))
        XCTAssertEqual(closeButton?.isEnabled, closeWasEnabled)
        XCTAssertEqual(minimizeButton?.isEnabled, minimizeWasEnabled)
        XCTAssertTrue(window.delegate === delegate)
    }

    func testConfigurationAppliesWhenAttachedAndAgainAfterWindowSetup() async {
        let window = makeWindow()
        defer { window.close() }
        let configuration = StudioWindowConfiguration.ConfigurationView(frame: .zero)
        window.contentView!.addSubview(configuration)
        assertLocked(window)
        XCTAssertEqual(configuration.intrinsicContentSize, .zero)
        XCTAssertNil(configuration.hitTest(.zero))
        XCTAssertFalse(configuration.isAccessibilityElement())

        // Model later setup by SwiftUI before the deferred policy application.
        window.isMovable = true
        window.styleMask.insert(.resizable)
        await drainMainQueue()

        assertLocked(window)
    }

    func testDeferredConfigurationUsesItsCurrentWindowAndDoesNotConfigureDetachedWindow() async {
        let first = makeWindow()
        let second = makeWindow()
        defer { first.close(); second.close() }
        let configuration = StudioWindowConfiguration.ConfigurationView(frame: .zero)
        first.contentView!.addSubview(configuration)
        configuration.removeFromSuperview()
        first.isMovable = true
        first.styleMask.insert(.resizable)
        second.contentView!.addSubview(configuration)
        second.isMovable = true
        second.styleMask.insert(.resizable)

        await drainMainQueue()

        XCTAssertTrue(first.isMovable)
        XCTAssertTrue(first.styleMask.contains(.resizable))
        assertLocked(second)
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: CGRect(x: 120, y: 180, width: 380, height: 405),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        return window
    }

    private func assertLocked(_ window: NSWindow, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(window.isMovable, file: file, line: line)
        XCTAssertFalse(window.isMovableByWindowBackground, file: file, line: line)
        XCTAssertFalse(window.styleMask.contains(.resizable), file: file, line: line)
        XCTAssertEqual(window.standardWindowButton(.zoomButton)?.isEnabled, false, file: file, line: line)
        XCTAssertTrue(window.collectionBehavior.contains(.fullScreenNone), file: file, line: line)
        XCTAssertTrue(window.collectionBehavior.contains(.fullScreenDisallowsTiling), file: file, line: line)
        XCTAssertFalse(window.collectionBehavior.contains(.fullScreenPrimary), file: file, line: line)
        XCTAssertFalse(window.collectionBehavior.contains(.fullScreenAuxiliary), file: file, line: line)
        XCTAssertFalse(window.collectionBehavior.contains(.fullScreenAllowsTiling), file: file, line: line)
    }

    private func drainMainQueue() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }
}

@MainActor
private final class WindowDelegate: NSObject, NSWindowDelegate {}
