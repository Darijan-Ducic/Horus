import AppKit
import AVFoundation
import QuartzCore
import SwiftUI

/// Keeps the moving preview and its drawing in one native coordinate system.
struct CameraPlacementCanvas: NSViewRepresentable {
    enum CameraState { case disabled, positioning, inactive, starting, running }

    let session: AVCaptureSession
    let cameraState: CameraState
    let displayFrame: CGRect
    let panelSize: CGSize
    let anchor: CGPoint
    let canMove: Bool
    let onMove: (CGPoint) -> Void
    let onActivate: () -> Void
    var effectState: CameraEffectState? = nil
    var onResize: ((CGRect) -> Void)? = nil

    func makeNSView(context: Context) -> CanvasView { CanvasView(frame: .zero) }

    func updateNSView(_ view: CanvasView, context: Context) {
        view.configure(session: session, cameraState: cameraState, displayFrame: displayFrame,
                       panelSize: panelSize, anchor: anchor, canMove: canMove,
                       onMove: onMove, onActivate: onActivate, effectState: effectState,
                       onResize: onResize)
    }

    static func dismantleNSView(_ view: CanvasView, coordinator: ()) { view.dismantle() }

    final class CanvasView: NSView {
        let bubbleLayer = CALayer()
        let contentLayer = CALayer()
        let contentMask = CAShapeLayer()
        let bubbleBorder = CAShapeLayer()
        let ringLayer = AudioReactiveRingLayer()
        let previewLayer = AVCaptureVideoPreviewLayer()
        private let placeholderLayer = PencilPlaceholderLayer()
        private let screenBorder = CAShapeLayer()
        private let icon = NSImageView()
        private let spinner = NSProgressIndicator()

        private var cameraState: CameraState = .inactive
        private var displayFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        private var panelSize = CGSize(width: 220, height: 220)
        private var anchor = CGPoint(x: 1, y: 0)
        private var canMove = true
        private var onMove: ((CGPoint) -> Void)?
        private var onActivate: (() -> Void)?
        private var onResize: ((CGRect) -> Void)?
        private var drag: Drag?
        private var hoverTrackingArea: NSTrackingArea?
        private let resizeEdgeWidth: CGFloat = 3
        private lazy var ringAnimator = CameraRingAnimator(view: self, ringLayer: ringLayer)

        private struct Drag {
            let region: CameraResizeGeometry.Region
            let pointer: CGPoint
            let frame: CGRect
            let displayFrame: CGRect
            let previewBounds: CGRect
            let previewScale: CGFloat
            let worldPointer: CGPoint
            let worldFace: CGRect
            var latestFace: CGRect
            var crossedThreshold = false
            var cancelled = false
        }

        var bubbleFrame: CGRect { bubbleLayer.frame }
        override var isOpaque: Bool { true }
        override var isFlipped: Bool { false }
        override var mouseDownCanMoveWindow: Bool { false }

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            layer?.backgroundColor = NSColor.white.cgColor
            layer?.masksToBounds = true
            layer?.addSublayer(ringLayer)
            layer?.addSublayer(bubbleLayer)
            bubbleLayer.shadowColor = NSColor.black.cgColor
            bubbleLayer.shadowOpacity = 0.14
            bubbleLayer.shadowRadius = 7
            bubbleLayer.shadowOffset = CGSize(width: 0, height: -3)
            bubbleLayer.addSublayer(contentLayer)
            contentLayer.mask = contentMask
            contentMask.fillColor = NSColor.black.cgColor
            contentLayer.addSublayer(placeholderLayer)
            contentLayer.addSublayer(previewLayer)
            previewLayer.videoGravity = .resizeAspectFill
            bubbleLayer.addSublayer(bubbleBorder)
            bubbleBorder.fillColor = nil
            bubbleBorder.strokeColor = NSColor.white.withAlphaComponent(0.9).cgColor
            bubbleBorder.lineWidth = 2
            screenBorder.fillColor = nil
            screenBorder.strokeColor = NSColor.black.cgColor
            screenBorder.lineWidth = 1
            screenBorder.zPosition = 10
            layer?.addSublayer(screenBorder)

            icon.image = NSImage(systemSymbolName: "video", accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 18, weight: .light))
            icon.contentTintColor = .white
            icon.imageScaling = .scaleProportionallyDown
            icon.setAccessibilityElement(false)
            addSubview(icon)
            spinner.style = .spinning
            spinner.controlSize = .small
            spinner.appearance = NSAppearance(named: .darkAqua)
            spinner.isDisplayedWhenStopped = false
            spinner.setAccessibilityElement(false)
            addSubview(spinner)
            setAccessibilityElement(true)
            setAccessibilityCustomActions([
                NSAccessibilityCustomAction(name: "Enable camera") { [weak self] in
                    self?.activateIfInactive() ?? false
                }
            ])
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        func configure(session: AVCaptureSession, cameraState: CameraState, displayFrame: CGRect,
                       panelSize: CGSize, anchor: CGPoint, canMove: Bool,
                       onMove: @escaping (CGPoint) -> Void, onActivate: @escaping () -> Void,
                       effectState: CameraEffectState? = nil,
                       onResize: ((CGRect) -> Void)? = nil) {
            if !canMove || cameraState == .disabled || self.displayFrame != displayFrame
                || (self.panelSize != panelSize && drag?.region != .resize) {
                drag?.cancelled = true
            }
            self.cameraState = cameraState
            self.displayFrame = displayFrame
            self.panelSize = panelSize
            self.anchor = anchor
            self.canMove = canMove
            self.onMove = onMove
            self.onActivate = onActivate
            self.onResize = onResize
            let accessibilityActions = [
                NSAccessibilityCustomAction(name: "Enable camera") { [weak self] in
                    self?.activateIfInactive() ?? false
                },
                NSAccessibilityCustomAction(name: "Increase camera size") { [weak self] in
                    self?.accessibilityPerformIncrement() ?? false
                },
                NSAccessibilityCustomAction(name: "Decrease camera size") { [weak self] in
                    self?.accessibilityPerformDecrement() ?? false
                }
            ]
            setAccessibilityCustomActions(cameraState == .positioning
                ? Array(accessibilityActions.dropFirst()) : accessibilityActions)
            bubbleLayer.isHidden = cameraState == .disabled
            ringLayer.isHidden = cameraState == .disabled
            setAccessibilityElement(cameraState != .disabled)
            let activeSession = cameraState == .running ? session : nil
            if previewLayer.session !== activeSession { previewLayer.session = activeSession }
            previewLayer.isHidden = cameraState != .running
            placeholderLayer.isHidden = cameraState == .running
            icon.isHidden = cameraState != .inactive && cameraState != .positioning
            if cameraState == .starting { spinner.startAnimation(nil) }
            else { spinner.stopAnimation(nil) }
            setAccessibilityRole(cameraState == .running || cameraState == .positioning ? .image : .button)
            setAccessibilityLabel(cameraState == .disabled ? "Screen preview. Camera off."
                : cameraState == .positioning ? "Camera position. Drag inside to move. Drag the border to resize."
                : cameraState == .running ? "Camera preview. Drag to move." : "Enable camera. Drag to position.")
            updateGeometry()
            ringAnimator.configure(effectState: effectState, enabled: cameraState == .running)
        }

        func dismantle() {
            drag = nil
            spinner.stopAnimation(nil)
            previewLayer.session = nil
            ringAnimator.dismantle()
            onMove = nil
            onActivate = nil
            onResize = nil
            if let hoverTrackingArea { removeTrackingArea(hoverTrackingArea) }
            hoverTrackingArea = nil
        }

        override func draw(_ dirtyRect: NSRect) {
            NSColor.white.setFill()
            bounds.fill()
        }

        override func layout() {
            super.layout()
            if let drag, drag.previewBounds != bounds { self.drag?.cancelled = true }
            updateGeometry()
        }

        override func viewDidChangeBackingProperties() {
            super.viewDidChangeBackingProperties()
            updateGeometry()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { window.acceptsMouseMovedEvents = true }
            else { drag?.cancelled = true }
            ringAnimator.windowDidChange()
        }

        override func viewDidHide() {
            super.viewDidHide()
            drag?.cancelled = true
            ringAnimator.updateVisibility()
        }

        override func viewDidUnhide() {
            super.viewDidUnhide()
            ringAnimator.updateVisibility()
        }

        private var previewInset: CGFloat {
            CameraPlacementGeometry.defaultOuterInset * bounds.width / max(1, displayFrame.width)
        }

        private var previewScale: CGFloat { bounds.width / max(1, displayFrame.width) }

        private func previewFrame(for desktopFrame: CGRect) -> CGRect {
            CGRect(x: bounds.minX + (desktopFrame.minX - displayFrame.minX) * previewScale,
                   y: bounds.minY + (desktopFrame.minY - displayFrame.minY) * previewScale,
                   width: desktopFrame.width * previewScale, height: desktopFrame.height * previewScale)
        }

        private var desktopFace: CGRect {
            if let drag, drag.region == .resize, !drag.cancelled { return drag.latestFace }
            return CameraPlacementGeometry.frame(size: panelSize, anchor: anchor, within: displayFrame)
        }

        private func applyResizedFace(_ face: CGRect) {
            panelSize = face.size
            anchor = CameraPlacementGeometry.anchor(for: face, within: displayFrame)
            updateGeometry()
        }

        private func updateGeometry() {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let frame = previewFrame(for: desktopFace)
            bubbleLayer.frame = frame
            let local = CGRect(origin: .zero, size: frame.size)
            contentLayer.frame = local
            contentMask.frame = local
            contentMask.path = CGPath(ellipseIn: local, transform: nil)
            bubbleLayer.shadowPath = CGPath(ellipseIn: local, transform: nil)
            bubbleBorder.frame = local
            bubbleBorder.path = CGPath(ellipseIn: local.insetBy(dx: 1, dy: 1), transform: nil)
            placeholderLayer.frame = local
            previewLayer.frame = local
            screenBorder.frame = bounds
            screenBorder.path = CGPath(rect: CGRect(origin: .zero, size: bounds.size).insetBy(dx: 0.5, dy: 0.5),
                                       transform: nil)
            let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
            ringLayer.configure(around: frame, contentsScale: scale)
            for drawingLayer in [bubbleLayer, contentLayer, contentMask, bubbleBorder,
                                 placeholderLayer, previewLayer, screenBorder] {
                drawingLayer.contentsScale = scale
            }
            placeholderLayer.setNeedsDisplay()
            if let connection = previewLayer.connection, connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = true
            }
            let iconSize = min(24, frame.width * 0.65)
            icon.frame = CGRect(x: frame.midX - iconSize / 2, y: frame.midY - iconSize / 2,
                                width: iconSize, height: iconSize)
            let spinnerSize = min(16, frame.width * 0.65)
            spinner.frame = CGRect(x: frame.midX - spinnerSize / 2, y: frame.midY - spinnerSize / 2,
                                   width: spinnerSize, height: spinnerSize)
            CATransaction.commit()
            // A small, opaque canvas redraws both the vacated and occupied regions.
            needsDisplay = true
            layer?.setNeedsDisplay()
            window?.invalidateCursorRects(for: self)
        }

        private func containsBubble(_ point: CGPoint) -> Bool {
            guard cameraState != .disabled else { return false }
            let radius = bubbleFrame.width / 2
            return radius > 0 && hypot(point.x - bubbleFrame.midX, point.y - bubbleFrame.midY) <= radius
        }

        private func region(at point: CGPoint) -> CameraResizeGeometry.Region? {
            guard cameraState != .disabled else { return nil }
            if canMove, onResize != nil {
                return CameraResizeGeometry.region(at: point, face: bubbleFrame, edgeWidth: resizeEdgeWidth)
            }
            return containsBubble(point) ? .move : nil
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            region(at: convert(point, from: superview)) != nil ? self : nil
        }

        override func mouseDown(with event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil)
            guard let region = region(at: point), previewScale.isFinite, previewScale > 0 else {
                drag = nil
                return
            }
            let worldPointer = CGPoint(x: displayFrame.minX + (point.x - bounds.minX) / previewScale,
                                       y: displayFrame.minY + (point.y - bounds.minY) / previewScale)
            let face = desktopFace
            drag = Drag(region: region, pointer: point, frame: bubbleFrame,
                        displayFrame: displayFrame, previewBounds: bounds, previewScale: previewScale,
                        worldPointer: worldPointer, worldFace: face, latestFace: face)
            updateCursor(at: point)
        }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDragged(with event: NSEvent) {
            guard var drag else { return }
            let point = convert(event.locationInWindow, from: nil)
            let dx = point.x - drag.pointer.x
            let dy = point.y - drag.pointer.y
            if drag.region == .resize || hypot(dx, dy) >= 3 { drag.crossedThreshold = true }
            if !canMove || cameraState == .disabled || bounds != drag.previewBounds
                || displayFrame != drag.displayFrame { drag.cancelled = true }
            self.drag = drag
            guard drag.crossedThreshold, !drag.cancelled else { return }
            if drag.region == .resize {
                guard let onResize else { self.drag?.cancelled = true; return }
                let worldPointer = CGPoint(
                    x: drag.displayFrame.minX + (point.x - drag.previewBounds.minX) / drag.previewScale,
                    y: drag.displayFrame.minY + (point.y - drag.previewBounds.minY) / drag.previewScale)
                let face = CameraResizeGeometry.resizedFace(drag.worldFace, from: drag.worldPointer,
                                                            to: worldPointer, within: drag.displayFrame)
                self.drag?.latestFace = face
                applyResizedFace(face)
                onResize(face)
                return
            }
            let proposed = drag.frame.offsetBy(dx: dx, dy: dy)
            let candidate = CameraPlacementGeometry.anchor(for: proposed, within: bounds, outerInset: previewInset)
            anchor = candidate
            updateGeometry()
            onMove?(candidate)
        }

        override func mouseUp(with event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil)
            let finishedDrag = drag
            drag = nil
            if let finishedDrag, !finishedDrag.cancelled, finishedDrag.region == .resize {
                applyResizedFace(finishedDrag.latestFace)
            }
            updateCursor(at: point)
            guard let drag = finishedDrag, drag.region == .move,
                  !drag.cancelled, !drag.crossedThreshold, cameraState == .inactive else { return }
            guard hypot(point.x - drag.pointer.x, point.y - drag.pointer.y) < 3,
                  containsBubble(point) else { return }
            _ = activateIfInactive()
        }

        private func activateIfInactive() -> Bool {
            guard cameraState == .inactive, let onActivate else { return false }
            onActivate()
            return true
        }

        override func accessibilityPerformPress() -> Bool { activateIfInactive() }

        override func accessibilityPerformIncrement() -> Bool { resizeAccessibly(by: 20) }
        override func accessibilityPerformDecrement() -> Bool { resizeAccessibly(by: -20) }

        private func resizeAccessibly(by delta: CGFloat) -> Bool {
            guard cameraState != .disabled, canMove, drag == nil, let onResize else { return false }
            let initial = desktopFace
            let size = CameraResizeGeometry.clampedDiameter(initial.width + delta)
            let face = CameraResizeGeometry.fittedFace(
                CGRect(x: initial.midX - size / 2, y: initial.midY - size / 2, width: size, height: size),
                within: displayFrame)
            guard face != initial else { return false }
            applyResizedFace(face)
            onResize(face)
            return true
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let hoverTrackingArea { removeTrackingArea(hoverTrackingArea) }
            let area = NSTrackingArea(rect: .zero,
                options: [.mouseEnteredAndExited, .mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect],
                owner: self, userInfo: nil)
            hoverTrackingArea = area
            addTrackingArea(area)
        }

        override func mouseEntered(with event: NSEvent) { updateCursor(for: event) }
        override func mouseMoved(with event: NSEvent) { updateCursor(for: event) }
        override func cursorUpdate(with event: NSEvent) { updateCursor(for: event) }
        override func mouseExited(with event: NSEvent) {
            if drag == nil { NSCursor.arrow.set() }
        }

        private func updateCursor(for event: NSEvent) {
            updateCursor(at: convert(event.locationInWindow, from: nil))
        }

        private func updateCursor(at point: CGPoint) {
            guard canMove, cameraState != .disabled else { NSCursor.arrow.set(); return }
            if let drag, !drag.cancelled {
                if drag.region == .resize {
                    CameraResizeCursor.cursor(at: drag.pointer, face: drag.frame, edgeWidth: resizeEdgeWidth).set()
                } else { NSCursor.closedHand.set() }
            } else if onResize != nil {
                CameraResizeCursor.cursor(at: point, face: bubbleFrame, edgeWidth: resizeEdgeWidth).set()
            } else if containsBubble(point) { NSCursor.openHand.set() }
            else { NSCursor.arrow.set() }
        }

        override func resetCursorRects() {
            if let window { updateCursor(at: convert(window.mouseLocationOutsideOfEventStream, from: nil)) }
        }

        override func accessibilityFrame() -> NSRect {
            guard let window else { return .zero }
            return window.convertToScreen(convert(bubbleFrame, to: nil))
        }
    }
}

private final class PencilPlaceholderLayer: CALayer {
    override init() {
        super.init()
        needsDisplayOnBoundsChange = true
    }

    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(in context: CGContext) {
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(bounds)
        let image = PencilTexture.image
        let tile = CGSize(width: CGFloat(image.width) / PencilTexture.scale,
                          height: CGFloat(image.height) / PencilTexture.scale)
        for x in stride(from: bounds.minX, to: bounds.maxX, by: tile.width) {
            for y in stride(from: bounds.minY, to: bounds.maxY, by: tile.height) {
                context.draw(image, in: CGRect(origin: CGPoint(x: x, y: y), size: tile))
            }
        }
    }
}
