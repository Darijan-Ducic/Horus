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
    private let fourth = CaptureDisplay(id: 99, frame: CGRect(x: 1920, y: 0, width: 1920, height: 1080),
                                        name: "Fourth Display")

    func testOnlyConnectedScreenIsAutomaticallySelectedAndCanBeLocked() {
        var selection = ScreenSelection()
        selection.refresh([external])

        XCTAssertEqual(selection.displayOptions.count, 1)
        XCTAssertEqual(selection.selectedID, external.id)
        XCTAssertEqual(selection.selectedDisplay, external)
        XCTAssertFalse(selection.isLocked)

        XCTAssertEqual(selection.lockSelection(), external)
        XCTAssertTrue(selection.isLocked)
        XCTAssertTrue(selection.lockedTargetIsValid)
        XCTAssertEqual(selection.lockedDisplay, external)
        XCTAssertEqual(selection.lockSelection(), external)
    }

    func testFirstScreenIsDefaultForTwoOrThreeConnectedDisplays() {
        for displays in [[builtIn, external], [builtIn, external, upper]] {
            var selection = ScreenSelection()
            selection.refresh(displays)

            XCTAssertEqual(selection.selectedID, builtIn.id)
            XCTAssertEqual(selection.selectedDisplay, builtIn)
            XCTAssertEqual(selection.selectedDisplayOption?.shortTitle, "Screen 1")
            XCTAssertFalse(selection.isLocked)
            XCTAssertEqual(selection.lockSelection(), builtIn)
        }
    }

    func testOptionsUseOSOrderRealNamesAndAtMostThreeTargets() {
        var selection = ScreenSelection()
        selection.refresh([external, builtIn, upper, fourth])

        XCTAssertEqual(selection.availableDisplays, [external, builtIn, upper, fourth])
        XCTAssertEqual(selection.displayOptions.map(\.id), [external.id, builtIn.id, upper.id])
        XCTAssertEqual(selection.displayOptions.map(\.number), [1, 2, 3])
        XCTAssertEqual(selection.displayOptions.map(\.shortTitle), ["Screen 1", "Screen 2", "Screen 3"])
        XCTAssertEqual(selection.displayOptions.map(\.title), [
            "Screen 1 · External Display", "Screen 2 · Built-in Display", "Screen 3 · Upper Display",
        ])
        XCTAssertFalse(selection.choose(id: fourth.id))
        XCTAssertFalse(selection.choose(id: 999))
        XCTAssertEqual(selection.selectedID, external.id)
    }

    func testOptionNamesTrimWhitespaceAndUseFallbackForEmptyNames() {
        let names = ["  Studio Display \n", " \n\t", ""]
        var selection = ScreenSelection()
        selection.refresh(names.enumerated().map { index, name in
            CaptureDisplay(id: CGDirectDisplayID(index + 1), frame: builtIn.frame, name: name)
        })

        XCTAssertEqual(selection.displayOptions.map(\.title), [
            "Screen 1 · Studio Display", "Screen 2 · Display", "Screen 3 · Display",
        ])
    }

    func testRecordLocksUsersSecondScreenChoiceWithoutChangingIt() {
        var selection = ScreenSelection()
        selection.refresh([builtIn, external, upper])
        XCTAssertTrue(selection.choose(id: external.id))

        // Record refreshes the inventory before locking the current menu choice.
        selection.refresh([builtIn, external, upper])
        XCTAssertEqual(selection.selectedDisplayOption?.shortTitle, "Screen 2")
        XCTAssertEqual(selection.lockSelection(), external)
        XCTAssertEqual(selection.selectedID, external.id)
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

    func testIdleChoiceFallsBackToFirstConnectedScreenWhenRemoved() {
        var selection = ScreenSelection()
        selection.refresh([builtIn, external])
        XCTAssertTrue(selection.choose(id: external.id))

        selection.refresh([builtIn])
        XCTAssertEqual(selection.selectedDisplay, builtIn)
        XCTAssertEqual(selection.selectedDisplayOption?.shortTitle, "Screen 1")
        XCTAssertFalse(selection.isLocked)
        XCTAssertFalse(selection.choose(id: external.id))

        selection.refresh([builtIn])
        XCTAssertEqual(selection.lockSelection(), builtIn)
    }

    func testIdleChoiceOutsideFirstThreeFallsBackToFirstEligibleDisplay() {
        var selection = ScreenSelection()
        selection.refresh([builtIn, external, upper, fourth])
        XCTAssertTrue(selection.choose(id: upper.id))

        selection.refresh([fourth, builtIn, external, upper])
        XCTAssertEqual(selection.availableDisplays.count, 4)
        XCTAssertEqual(selection.selectedDisplay, fourth)
        XCTAssertEqual(selection.selectedDisplayOption?.shortTitle, "Screen 1")
        XCTAssertFalse(selection.choose(id: upper.id))
    }

    func testLockedChoicesAndNumberingSurviveNewFourthDisplayAndReordering() {
        var selection = ScreenSelection()
        selection.refresh([builtIn, external, upper])
        XCTAssertTrue(selection.choose(id: upper.id))
        XCTAssertEqual(selection.lockSelection(), upper)
        let lockedOptions = selection.displayOptions

        // The target becomes the fourth live item but is still physically available.
        selection.refresh([fourth, external, builtIn, upper])
        XCTAssertEqual(selection.availableDisplays.map(\.id), [fourth.id, external.id, builtIn.id, upper.id])
        XCTAssertTrue(selection.lockedTargetIsValid)
        XCTAssertEqual(selection.displayOptions, lockedOptions)
        XCTAssertEqual(selection.selectedDisplayOption?.title, "Screen 3 · Upper Display")
        XCTAssertEqual(selection.selectedDisplay, upper)
        XCTAssertEqual(selection.lockSelection(), upper)
        XCTAssertFalse(selection.choose(id: fourth.id))

        selection.unlock()
        XCTAssertEqual(selection.displayOptions.map(\.id), [fourth.id, external.id, builtIn.id])
        XCTAssertEqual(selection.selectedDisplay, fourth)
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
        XCTAssertEqual(selection.selectedDisplayOption?.title, "Screen 2 · External Display")
        XCTAssertNil(selection.lockSelection())
        XCTAssertFalse(selection.choose(id: builtIn.id))

        selection.unlock()
        XCTAssertEqual(selection.selectedDisplay, builtIn)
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
        XCTAssertEqual(selection.selectedDisplayOption?.title, "Screen 2 · External Display")

        selection.unlock()
        XCTAssertEqual(selection.selectedID, external.id)
        XCTAssertEqual(selection.selectedDisplay, renamedExternal)
        XCTAssertEqual(selection.selectedDisplayOption?.title, "Screen 1 · Renamed Display")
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
        XCTAssertTrue(selection.displayOptions.isEmpty)
        XCTAssertNil(selection.selectedDisplay)
        XCTAssertNil(selection.lockSelection())
        XCTAssertFalse(selection.choose(id: external.id))
        XCTAssertFalse(selection.isLocked)

        selection.refresh([external])
        XCTAssertEqual(selection.selectedDisplay, external)
        XCTAssertEqual(selection.lockSelection(), external)
    }

    func testIdleSelectionClearsWhenAllScreensDisconnectAndDefaultsOnReconnect() {
        var selection = ScreenSelection()
        selection.refresh([builtIn, external])
        XCTAssertTrue(selection.choose(id: external.id))

        selection.refresh([])
        XCTAssertNil(selection.selectedID)
        XCTAssertNil(selection.selectedDisplayOption)
        XCTAssertNil(selection.lockSelection())

        selection.refresh([upper, builtIn])
        XCTAssertEqual(selection.selectedDisplay, upper)
        XCTAssertEqual(selection.selectedDisplayOption?.shortTitle, "Screen 1")
    }
}
