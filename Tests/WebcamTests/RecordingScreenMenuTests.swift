import AppKit
import CoreGraphics
import SwiftUI
import XCTest
@testable import Horus

@MainActor
final class RecordingScreenMenuTests: XCTestCase {
    private var options: [RecordingDisplayOption] {
        let names = ["Built-in Retina Display", "ARZOPA", "Dell UltraSharp Display with a long product name", "Fourth Display"]
        let ids: [CGDirectDisplayID] = [10, 42, 77, 99]
        return names.enumerated().map { index, name in
            RecordingDisplayOption(number: index + 1,
                display: CaptureDisplay(id: ids[index],
                    frame: CGRect(x: CGFloat(index) * 1440, y: 0, width: 1440, height: 900), name: name))
        }
    }

    func testNativeMenuEagerlyContainsThreeFullTitlesAndPhysicalDisplayIDs() {
        let button = makeButton()

        XCTAssertNil(button.window)
        XCTAssertEqual(button.numberOfItems, 3)
        XCTAssertEqual(button.itemTitles, [
            "Screen 1 · Built-in Retina Display",
            "Screen 2 · ARZOPA",
            "Screen 3 · Dell UltraSharp Display with a long product name",
        ])
        XCTAssertEqual(button.itemArray.map(\.tag), [10, 42, 77])
        XCTAssertEqual(button.itemArray.map(\.state), [.on, .off, .off])
        XCTAssertFalse(button.menu?.autoenablesItems ?? true)
        XCTAssertTrue(button.itemArray.allSatisfy(\.isEnabled))
        XCTAssertEqual(button.intrinsicContentSize, CGSize(width: 114, height: 30))
        XCTAssertEqual(button.frame.size, CGSize(width: 114, height: 30))
        XCTAssertTrue(button.isTransparent)
    }

    func testClosedTitleUsesASeparateShortItemWithoutChangingFullMenuTitles() throws {
        let button = makeButton(selectedID: 42)
        let cell = try XCTUnwrap(button.cell as? NSPopUpButtonCell)
        let closedItem = try XCTUnwrap(cell.menuItem)

        XCTAssertFalse(cell.usesItemFromMenu)
        XCTAssertEqual(cell.arrowPosition, .noArrow)
        XCTAssertEqual(closedItem.title, "Screen 2")
        XCTAssertEqual(button.title, "Screen 2")
        XCTAssertFalse(button.itemArray.contains { $0 === closedItem })
        XCTAssertEqual(button.selectedItem?.title, "Screen 2 · ARZOPA")
        XCTAssertEqual(button.itemArray.map(\.state), [.off, .on, .off])
        XCTAssertEqual(button.toolTip, "Screen 2 · ARZOPA")
        XCTAssertEqual(button.accessibilityLabel(), "Screen")
        XCTAssertEqual(button.accessibilityValue() as? String, "Screen 2 · ARZOPA")
    }

    func testMissingOrIneligibleSelectionDefaultsToScreenOne() {
        let selections: [CGDirectDisplayID?] = [nil, 99, 999]
        for selectedID in selections {
            let button = makeButton(selectedID: selectedID)
            XCTAssertEqual(button.selectedItem?.tag, 10)
            XCTAssertEqual(button.title, "Screen 1")
            XCTAssertEqual(button.itemArray.map(\.state), [.on, .off, .off])
        }
    }

    func testNativeTargetActionSelectsSecondAndThirdPhysicalDisplays() {
        var selected: [CGDirectDisplayID] = []
        let button = makeButton(onSelect: { selected.append($0) })
        let fullTitles = button.itemTitles

        // Exercise the same target/action used by AppKit after native menu selection.
        button.selectItem(at: 1)
        XCTAssertTrue(button.sendAction(button.action, to: button.target))
        XCTAssertEqual(selected, [42])
        XCTAssertEqual(button.title, "Screen 2")
        XCTAssertEqual(button.itemArray.map(\.state), [.off, .on, .off])

        button.selectItem(at: 2)
        XCTAssertTrue(button.sendAction(button.action, to: button.target))
        XCTAssertEqual(selected, [42, 77])
        XCTAssertEqual(button.title, "Screen 3")
        XCTAssertEqual(button.itemArray.map(\.state), [.off, .off, .on])
        XCTAssertEqual(button.itemTitles, fullTitles)
        XCTAssertEqual(button.accessibilityValue() as? String, fullTitles[2])
        XCTAssertNil(button.window)
    }

    func testProgrammaticInventoryAndSelectionUpdatesNeverSendCallbacks() {
        var selected: [CGDirectDisplayID] = []
        let button = makeButton(onSelect: { selected.append($0) })
        button.configure(options: options, selectedID: 77, isEnabled: true,
                         onSelect: { selected.append($0) })
        button.configure(options: Array(options.prefix(2)), selectedID: 42, isEnabled: true,
                         onSelect: { selected.append($0) })

        XCTAssertTrue(selected.isEmpty)
        XCTAssertEqual(button.numberOfItems, 2)
        XCTAssertEqual(button.selectedItem?.tag, 42)
        XCTAssertEqual(button.title, "Screen 2")
        XCTAssertEqual(button.itemArray.map(\.state), [.off, .on])
    }

    func testDisabledNativeActionCannotChangeTheConfiguredDisplay() {
        var selected: [CGDirectDisplayID] = []
        let button = makeButton(selectedID: 42, isEnabled: false,
                                onSelect: { selected.append($0) })

        XCTAssertFalse(button.isEnabled)
        XCTAssertTrue(button.itemArray.allSatisfy { !$0.isEnabled })
        // A forced target/action must still be guarded even if AppKit selection was changed.
        button.selectItem(at: 2)
        _ = button.sendAction(button.action, to: button.target)

        XCTAssertTrue(selected.isEmpty)
        XCTAssertEqual(button.selectedItem?.tag, 42)
        XCTAssertEqual(button.title, "Screen 2")
        XCTAssertEqual(button.itemArray.map(\.state), [.off, .on, .off])
    }

    func testHostedBusyMenuStaysDisabledAfterSwiftUIAppliesItsEnvironment() throws {
        _ = NSApplication.shared
        var selected: [CGDirectDisplayID] = []
        let host = NSHostingView(rootView: RecordingScreenMenu(
            options: options, selectedID: 42, isEnabled: false,
            onSelect: { selected.append($0) }))
        host.frame = CGRect(x: 0, y: 0, width: 220, height: 30)
        let window = NSWindow(contentRect: CGRect(x: -2000, y: -2000, width: 220, height: 30),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer {
            window.contentView = nil
            window.close()
        }

        // Attaching and settling the real host exercises SwiftUI's native enabled-state
        // propagation, which a directly configured NSPopUpButton cannot cover.
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        host.layoutSubtreeIfNeeded()
        func buttons(in view: NSView) -> [RecordingScreenPopUp.Button] {
            view.subviews.flatMap { child in
                (child as? RecordingScreenPopUp.Button).map { [$0] } ?? buttons(in: child)
            }
        }
        let embeddedButtons = buttons(in: host)
        XCTAssertEqual(embeddedButtons.count, 1)
        let button = try XCTUnwrap(embeddedButtons.first)
        XCTAssertFalse(window.isVisible)
        XCTAssertFalse(button.isEnabled)
        XCTAssertEqual(button.numberOfItems, 3)
        XCTAssertTrue(button.itemArray.allSatisfy { !$0.isEnabled })

        button.selectItem(at: 2)
        XCTAssertTrue(button.sendAction(button.action, to: button.target))
        XCTAssertTrue(selected.isEmpty)
        XCTAssertEqual(button.selectedItem?.tag, 42)
        XCTAssertEqual(button.itemArray.map(\.state), [.off, .on, .off])
        XCTAssertFalse(window.isVisible)
    }

    private func makeButton(selectedID: CGDirectDisplayID? = 10, isEnabled: Bool = true,
                            onSelect: @escaping (CGDirectDisplayID) -> Void = { _ in }) -> RecordingScreenPopUp.Button {
        // NSControl.sendAction routes through NSApplication, even without a window.
        _ = NSApplication.shared
        let button = RecordingScreenPopUp.Button(frame: CGRect(x: 0, y: 0, width: 114, height: 30),
                                                 pullsDown: false)
        button.configure(options: options, selectedID: selectedID,
                         isEnabled: isEnabled, onSelect: onSelect)
        return button
    }
}
