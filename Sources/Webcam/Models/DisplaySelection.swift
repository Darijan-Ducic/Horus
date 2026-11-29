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

struct RecordingDisplayOption: Identifiable, Equatable {
    let number: Int
    let display: CaptureDisplay

    var id: CGDirectDisplayID { display.id }
    var shortTitle: String { "Screen \(number)" }
    var title: String {
        let name = display.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(shortTitle) · \(name.isEmpty ? "Display" : name)"
    }
}

/// The inventory may change while a recording keeps its original physical target.
struct ScreenSelection {
    private(set) var availableDisplays: [CaptureDisplay] = []
    private(set) var selectedID: CGDirectDisplayID?
    private(set) var lockedDisplay: CaptureDisplay?
    // Keep the chosen Screen N label stable while validating against the full live inventory.
    private var lockedOptions: [RecordingDisplayOption]?

    var displayOptions: [RecordingDisplayOption] {
        lockedOptions ?? availableDisplays.prefix(3).enumerated().map {
            RecordingDisplayOption(number: $0.offset + 1, display: $0.element)
        }
    }

    var selectedDisplay: CaptureDisplay? {
        lockedDisplay ?? availableDisplays.first(where: { $0.id == selectedID })
    }
    var selectedDisplayOption: RecordingDisplayOption? {
        displayOptions.first(where: { $0.id == selectedID })
    }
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
        if !displayOptions.contains(where: { $0.id == selectedID }) {
            selectedID = displayOptions.first?.id
        }
    }

    @discardableResult
    mutating func choose(id: CGDirectDisplayID) -> Bool {
        guard !isLocked, displayOptions.contains(where: { $0.id == id }) else { return false }
        selectedID = id
        return true
    }

    @discardableResult
    mutating func lockSelection() -> CaptureDisplay? {
        guard lockedTargetIsValid, let selectedDisplay else { return nil }
        if !isLocked { lockedOptions = displayOptions }
        lockedDisplay = selectedDisplay
        return selectedDisplay
    }

    mutating func unlock() {
        lockedDisplay = nil
        lockedOptions = nil
        refresh(availableDisplays)
    }
}
