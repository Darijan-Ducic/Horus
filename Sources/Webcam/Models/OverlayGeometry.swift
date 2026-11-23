import CoreGraphics
import Foundation

/// Placement calculations use AppKit's global, bottom-left coordinate system.
struct OverlayGeometry {
    /// Clips a panel to its display and expresses the result in unit coordinates.
    static func normalizedRect(panelFrame: CGRect, displayFrame: CGRect) -> CGRect {
        guard isFinite(panelFrame), isFinite(displayFrame) else { return .zero }
        let display = displayFrame.standardized
        guard display.width > 0, display.height > 0 else { return .zero }
        let visible = panelFrame.standardized.intersection(display)
        guard !visible.isNull, !visible.isEmpty else { return .zero }

        let minX = unit((visible.minX - display.minX) / display.width)
        let minY = unit((visible.minY - display.minY) / display.height)
        let maxX = unit((visible.maxX - display.minX) / display.width)
        let maxY = unit((visible.maxY - display.minY) / display.height)
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// Moves a panel inside the display, reducing its size proportionally if needed.
    static func clampedFrame(_ frame: CGRect, within displayFrame: CGRect, inset: CGFloat = 16) -> CGRect {
        guard isFinite(frame), isFinite(displayFrame) else { return .zero }
        let display = displayFrame.standardized
        guard display.width > 0, display.height > 0 else {
            return CGRect(origin: display.origin, size: .zero)
        }
        let panel = frame.standardized
        // Drop an inset that would consume an entire axis on a very small display.
        let requestedInset = inset.isFinite ? max(0, inset) : 0
        let horizontalInset = requestedInset * 2 < display.width ? requestedInset : 0
        let verticalInset = requestedInset * 2 < display.height ? requestedInset : 0
        let bounds = display.insetBy(dx: horizontalInset, dy: verticalInset)
        let scale = min(1, panel.width > 0 ? bounds.width / panel.width : 1,
                        panel.height > 0 ? bounds.height / panel.height : 1)
        let size = CGSize(width: panel.width * scale, height: panel.height * scale)
        return CGRect(
            x: min(max(panel.minX, bounds.minX), bounds.maxX - size.width),
            y: min(max(panel.minY, bounds.minY), bounds.maxY - size.height),
            width: size.width,
            height: size.height
        )
    }

    /// Starts the panel in the lower-right corner of the selected display.
    static func defaultFrame(in displayFrame: CGRect, size: CGSize) -> CGRect {
        let proposed = CGRect(x: displayFrame.maxX - size.width - 24,
                              y: displayFrame.minY + 24,
                              width: size.width, height: size.height)
        return clampedFrame(proposed, within: displayFrame, inset: 24)
    }

    /// Produces encoder-friendly even dimensions, rounding down without upscaling.
    /// Inputs smaller than two pixels use the minimum supported size of 2 × 2.
    static func outputSize(displaySize: CGSize, maxDimension: CGFloat = 2560) -> CGSize {
        guard displaySize.width.isFinite, displaySize.height.isFinite,
              displaySize.width > 0, displaySize.height > 0,
              maxDimension.isFinite, maxDimension > 0 else {
            return CGSize(width: 2, height: 2)
        }
        let scale = min(1, maxDimension / max(displaySize.width, displaySize.height))
        func even(_ value: CGFloat) -> CGFloat { max(2, floor(value / 2) * 2) }
        return CGSize(width: even(displaySize.width * scale), height: even(displaySize.height * scale))
    }

    private static func unit(_ value: CGFloat) -> CGFloat { min(1, max(0, value)) }

    private static func isFinite(_ rect: CGRect) -> Bool {
        rect.origin.x.isFinite && rect.origin.y.isFinite && rect.width.isFinite && rect.height.isFinite
    }
}
