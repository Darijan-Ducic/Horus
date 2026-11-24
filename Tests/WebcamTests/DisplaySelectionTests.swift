import CoreGraphics
import XCTest
@testable import Horus

final class DisplaySelectionTests: XCTestCase {
    private let builtIn = CaptureDisplay(id: 10, frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                         name: "Built-in Display")
    private let external = CaptureDisplay(id: 42, frame: CGRect(x: -1920, y: -200, width: 1920, height: 1080),
                                          name: "External Display")
    private let upper = CaptureDisplay(id: 77, frame: CGRect(x: 0, y: 900, width: 1920, height: 1080),
                                       name: "Upper Display")

    func testOnlyConnectedScreenIsAutomaticallySelectedAndCanBeLocked() {
        var selection = ScreenSelection()
        selection.refresh([external])

        XCTAssertFalse(selection.requiresChoice)
        XCTAssertEqual(selection.selectedID, external.id)
        XCTAssertEqual(selection.selectedDisplay, external)
        XCTAssertFalse(selection.isLocked)

        XCTAssertEqual(selection.lockSelection(), external)
        XCTAssertTrue(selection.isLocked)
        XCTAssertTrue(selection.lockedTargetIsValid)
        XCTAssertEqual(selection.lockedDisplay, external)
        XCTAssertEqual(selection.lockSelection(), external)
    }

    func testMultipleScreensRequireExplicitChoiceBeforeTargetCanBeLocked() {
        var selection = ScreenSelection()
        selection.refresh([builtIn, external])

        XCTAssertTrue(selection.requiresChoice)
        XCTAssertNil(selection.selectedID)
        XCTAssertNil(selection.selectedDisplay)
        XCTAssertNil(selection.lockSelection())
        XCTAssertFalse(selection.isLocked)
        XCTAssertFalse(selection.choose(id: 999))
        XCTAssertNil(selection.lockSelection())

        XCTAssertTrue(selection.choose(id: external.id))
        XCTAssertEqual(selection.selectedDisplay, external)
        XCTAssertEqual(selection.lockSelection(), external)
        XCTAssertEqual(selection.lockedDisplay?.frame.minX, -1920)
    }

    func testChosenPhysicalScreenSurvivesInventoryReorderingAndAnotherScreenConnecting() {
        var selection = ScreenSelection()
        selection.refresh([builtIn, external])
        XCTAssertTrue(selection.choose(id: external.id))

        selection.refresh([upper, external, builtIn])
        XCTAssertEqual(selection.availableDisplays.map(\.id), [upper.id, external.id, builtIn.id])
        XCTAssertEqual(selection.selectedID, external.id)
        XCTAssertEqual(selection.selectedDisplay, external)

        selection.refresh([builtIn, upper, external])
        XCTAssertEqual(selection.selectedDisplay, external)
        XCTAssertEqual(selection.lockSelection(), external)
    }

    func testRemovedChoiceCannotConfirmOrSilentlyFallBackToTheRemainingScreen() {
        var selection = ScreenSelection()
        selection.refresh([builtIn, external])
        XCTAssertTrue(selection.choose(id: external.id))

        selection.refresh([builtIn])
        XCTAssertNil(selection.selectedDisplay)
        XCTAssertNil(selection.lockSelection())
        XCTAssertFalse(selection.isLocked)
        XCTAssertFalse(selection.choose(id: external.id))

        // Repeated screen notifications must not turn an invalidated choice into a different target.
        selection.refresh([builtIn])
        XCTAssertNil(selection.selectedDisplay)
        XCTAssertNil(selection.lockSelection())

        XCTAssertTrue(selection.choose(id: builtIn.id))
        XCTAssertEqual(selection.lockSelection(), builtIn)
    }

    func testLockRejectsTargetChangesUntilExplicitlyUnlocked() {
        var selection = ScreenSelection()
        selection.refresh([builtIn, external])
        XCTAssertTrue(selection.choose(id: external.id))
        XCTAssertEqual(selection.lockSelection(), external)

        XCTAssertFalse(selection.choose(id: builtIn.id))
        selection.refresh([upper, builtIn, external])
        XCTAssertTrue(selection.lockedTargetIsValid)
        XCTAssertEqual(selection.selectedID, external.id)
        XCTAssertEqual(selection.selectedDisplay, external)
        XCTAssertEqual(selection.lockSelection(), external)

        selection.unlock()
        XCTAssertFalse(selection.isLocked)
        XCTAssertTrue(selection.choose(id: upper.id))
        XCTAssertEqual(selection.lockSelection(), upper)
    }

    func testDisconnectingLockedTargetInvalidatesItWithoutSwitchingToAnotherScreen() {
        var selection = ScreenSelection()
        selection.refresh([builtIn, external])
        XCTAssertTrue(selection.choose(id: external.id))
        XCTAssertEqual(selection.lockSelection(), external)

        selection.refresh([builtIn])
        XCTAssertTrue(selection.isLocked)
        XCTAssertFalse(selection.lockedTargetIsValid)
        XCTAssertEqual(selection.lockedDisplay, external)
        XCTAssertEqual(selection.selectedDisplay, external)
        XCTAssertNil(selection.lockSelection())
        XCTAssertFalse(selection.choose(id: builtIn.id))
    }

    func testChangingLockedScreenFrameInvalidatesCaptureUntilANewTargetIsExplicitlyLocked() {
        var selection = ScreenSelection()
        selection.refresh([builtIn, external])
        XCTAssertTrue(selection.choose(id: external.id))
        XCTAssertEqual(selection.lockSelection(), external)
        let movedExternal = CaptureDisplay(id: external.id,
                                           frame: CGRect(x: 1440, y: 0, width: 1920, height: 1080),
                                           name: external.name)

        selection.refresh([builtIn, movedExternal])
        XCTAssertFalse(selection.lockedTargetIsValid)
        XCTAssertEqual(selection.lockedDisplay, external)
        XCTAssertEqual(selection.selectedDisplay, external)
        XCTAssertNil(selection.lockSelection())
        XCTAssertFalse(selection.choose(id: movedExternal.id))

        selection.unlock()
        XCTAssertTrue(selection.choose(id: movedExternal.id))
        XCTAssertEqual(selection.lockSelection(), movedExternal)
        XCTAssertTrue(selection.lockedTargetIsValid)
    }

    func testScreenRenameAndInventoryOrderDoNotInvalidateLockedPhysicalTarget() {
        var selection = ScreenSelection()
        selection.refresh([builtIn, external])
        XCTAssertTrue(selection.choose(id: external.id))
        XCTAssertEqual(selection.lockSelection(), external)
        let renamedExternal = CaptureDisplay(id: external.id, frame: external.frame, name: "Renamed Display")

        selection.refresh([renamedExternal, builtIn])
        XCTAssertTrue(selection.lockedTargetIsValid)
        XCTAssertEqual(selection.lockSelection(), external)
        XCTAssertEqual(selection.selectedDisplay, external)

        selection.unlock()
        XCTAssertEqual(selection.selectedID, external.id)
        XCTAssertEqual(selection.selectedDisplay, renamedExternal)
    }

    func testPixelModeOrBackingScaleChangeInvalidatesLockedTargetEvenIfItsFrameIsUnchanged() {
        let original = CaptureDisplay(id: external.id, frame: external.frame, name: external.name,
                                      pixelSize: CGSize(width: 3840, height: 2160), backingScale: 2)
        let changedModes = [
            CaptureDisplay(id: original.id, frame: original.frame, name: original.name,
                           pixelSize: CGSize(width: 1920, height: 1080), backingScale: 2),
            CaptureDisplay(id: original.id, frame: original.frame, name: original.name,
                           pixelSize: original.pixelSize, backingScale: 1),
        ]

        for changedMode in changedModes {
            var selection = ScreenSelection()
            selection.refresh([builtIn, original])
            XCTAssertTrue(selection.choose(id: original.id))
            XCTAssertEqual(selection.lockSelection(), original)

            selection.refresh([builtIn, changedMode])
            XCTAssertFalse(selection.lockedTargetIsValid)
            XCTAssertEqual(selection.lockedDisplay, original)
            XCTAssertNil(selection.lockSelection())

            selection.unlock()
            XCTAssertTrue(selection.choose(id: changedMode.id))
            XCTAssertEqual(selection.lockSelection(), changedMode)
        }
    }

    func testNoConnectedScreensBlocksCaptureUntilAScreenBecomesAvailable() {
        var selection = ScreenSelection()
        selection.refresh([])
        XCTAssertNil(selection.selectedDisplay)
        XCTAssertNil(selection.lockSelection())
        XCTAssertFalse(selection.choose(id: external.id))
        XCTAssertFalse(selection.isLocked)

        selection.refresh([external])
        XCTAssertEqual(selection.selectedDisplay, external)
        XCTAssertEqual(selection.lockSelection(), external)
    }
}
