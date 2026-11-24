import CoreGraphics
import Foundation

struct CaptureDisplay: Identifiable, Equatable {
    let id: CGDirectDisplayID
    let frame: CGRect
    let name: String
    let pixelSize: CGSize?
    let backingScale: CGFloat?

    init(id: CGDirectDisplayID, frame: CGRect, name: String = "Display",
         pixelSize: CGSize? = nil, backingScale: CGFloat? = nil) {
        self.id = id
        self.frame = frame
        self.name = name
        self.pixelSize = pixelSize
        self.backingScale = backingScale
    }
}

/// The inventory may change while a recording keeps its original physical target.
struct ScreenSelection {
    private(set) var availableDisplays: [CaptureDisplay] = []
    private(set) var selectedID: CGDirectDisplayID?
    private(set) var lockedDisplay: CaptureDisplay?
    private var selectionWasInvalidated = false

    var selectedDisplay: CaptureDisplay? {
        lockedDisplay ?? availableDisplays.first(where: { $0.id == selectedID })
    }
    var requiresChoice: Bool { availableDisplays.count > 1 }
    var isLocked: Bool { lockedDisplay != nil }
    var lockedTargetIsValid: Bool {
        guard let lockedDisplay else { return true }
        return availableDisplays.contains {
            $0.id == lockedDisplay.id && $0.frame == lockedDisplay.frame
                && $0.pixelSize == lockedDisplay.pixelSize && $0.backingScale == lockedDisplay.backingScale
        }
    }

    mutating func refresh(_ displays: [CaptureDisplay]) {
        availableDisplays = displays
        guard !isLocked else { return }
        if let selectedID, !displays.contains(where: { $0.id == selectedID }) {
            self.selectedID = nil
            // A disconnected choice must not turn into a different screen at confirmation.
            selectionWasInvalidated = true
        }
        if selectedID == nil, !selectionWasInvalidated, displays.count == 1 {
            selectedID = displays[0].id
        }
    }

    @discardableResult
    mutating func choose(id: CGDirectDisplayID) -> Bool {
        guard !isLocked, availableDisplays.contains(where: { $0.id == id }) else { return false }
        selectedID = id
        selectionWasInvalidated = false
        return true
    }

    @discardableResult
    mutating func lockSelection() -> CaptureDisplay? {
        guard lockedTargetIsValid, let selectedDisplay else { return nil }
        lockedDisplay = selectedDisplay
        return selectedDisplay
    }

    mutating func unlock() {
        lockedDisplay = nil
        refresh(availableDisplays)
    }
}
