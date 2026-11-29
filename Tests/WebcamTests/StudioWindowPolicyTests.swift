import AppKit
import XCTest
@testable import Horus

@MainActor
final class StudioWindowPolicyTests: XCTestCase {
    func testStudioLookupPrefersIdentifierAndFallsBackToTitle() {
        let identified = makeWindow()
        let titled = makeWindow()
        let unrelated = makeWindow()
        defer { identified.close(); titled.close(); unrelated.close() }
        identified.identifier = NSUserInterfaceItemIdentifier("studio")
        identified.title = "Studio fixture"
        titled.title = "Horus"
        unrelated.title = "Recording controls"

        XCTAssertTrue(StudioWindowPolicy.studioWindow(in: [titled, unrelated, identified]) === identified)
        XCTAssertTrue(StudioWindowPolicy.studioWindow(in: [unrelated, titled]) === titled)
        XCTAssertNil(StudioWindowPolicy.studioWindow(in: [unrelated]))
        XCTAssertNil(StudioWindowPolicy.studioWindow(in: []))
    }

    func testHidingStudioPreservesWindowAndLeavesOtherWindowsVisible() {
        let studio = makeWindow()
        let other = makeWindow()
        defer { studio.close(); other.close() }
        studio.identifier = NSUserInterfaceItemIdentifier("studio")
        other.title = "Recording controls"
        for window in [studio, other] {
            window.setFrameOrigin(CGPoint(x: -10_000, y: -10_000))
            window.orderFront(nil)
        }
        let delegate = WindowDelegate()
        studio.delegate = delegate
        StudioWindowPolicy.apply(to: studio)
        let frame = studio.frame
        let content = studio.contentView
        let style = studio.styleMask
        XCTAssertTrue(studio.isVisible)
        XCTAssertTrue(other.isVisible)

        StudioWindowPolicy.hideStudio(in: [other, studio])
        StudioWindowPolicy.hideStudio(in: [other, studio])
        StudioWindowPolicy.hideStudio(in: [])

        XCTAssertFalse(studio.isVisible)
        XCTAssertFalse(studio.isMiniaturized)
        XCTAssertTrue(other.isVisible)
        XCTAssertEqual(studio.frame, frame)
        XCTAssertEqual(studio.styleMask, style)
        XCTAssertTrue(studio.contentView === content)
        XCTAssertTrue(studio.delegate === delegate)
        assertFixedSizeAndMovable(studio)

        studio.makeKeyAndOrderFront(nil)
        XCTAssertTrue(studio.isVisible)
        XCTAssertEqual(studio.frame, frame)
        XCTAssertTrue(studio.contentView === content)
    }

    func testPolicyAllowsMovementWhileLockingResizeZoomAndFullScreenWithoutChangingWindowGeometry() {
        let window = makeWindow()
        defer { window.close() }
        window.isMovable = false
        window.isMovableByWindowBackground = false
        window.collectionBehavior = [.fullScreenPrimary, .fullScreenAllowsTiling, .moveToActiveSpace]
        let initialFrame = window.frame
        let initialContentSize = window.contentView!.frame.size

        StudioWindowPolicy.apply(to: window)

        assertFixedSizeAndMovable(window)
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

        assertFixedSizeAndMovable(window)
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
        assertFixedSizeAndMovable(window)
        XCTAssertEqual(configuration.intrinsicContentSize, .zero)
        XCTAssertNil(configuration.hitTest(.zero))
        XCTAssertFalse(configuration.isAccessibilityElement())

        // Model later setup by SwiftUI before the deferred policy application.
        window.isMovable = false
        window.isMovableByWindowBackground = false
        window.styleMask.insert(.resizable)
        await drainMainQueue()

        assertFixedSizeAndMovable(window)
    }

    func testDeferredConfigurationUsesItsCurrentWindowAndDoesNotConfigureDetachedWindow() async {
        let first = makeWindow()
        let second = makeWindow()
        defer { first.close(); second.close() }
        let configuration = StudioWindowConfiguration.ConfigurationView(frame: .zero)
        first.contentView!.addSubview(configuration)
        configuration.removeFromSuperview()
        first.isMovable = false
        first.styleMask.insert(.resizable)
        second.contentView!.addSubview(configuration)
        second.isMovable = false
        second.styleMask.insert(.resizable)

        await drainMainQueue()

        XCTAssertFalse(first.isMovable)
        XCTAssertTrue(first.styleMask.contains(.resizable))
        assertFixedSizeAndMovable(second)
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: CGRect(x: 120, y: 180, width: 380, height: 405),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        return window
    }

    private func assertFixedSizeAndMovable(_ window: NSWindow, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(window.isMovable, file: file, line: line)
        XCTAssertTrue(window.isMovableByWindowBackground, file: file, line: line)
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
