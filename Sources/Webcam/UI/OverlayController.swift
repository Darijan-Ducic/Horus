import AppKit
import AVFoundation
import QuartzCore
import SwiftUI

@MainActor
final class OverlayController: NSObject, NSWindowDelegate {
    private unowned let model: AppModel
    private var cameraPanel: NSPanel?
    private var controlsPanel: NSPanel?
    private var isConstraining = false

    init(model: AppModel) { self.model = model; super.init() }

    var normalizedCameraRect: CGRect {
        guard let display = model.selectedDisplay else { return .zero }
        // A hidden panel may still belong to the preceding recording's screen.
        let frame = CameraPlacementGeometry.frame(size: model.cameraPanelSize,
            anchor: model.cameraPlacement, within: display.frame)
        return OverlayGeometry.normalizedRect(panelFrame: frame, displayFrame: display.frame)
    }

    func showCamera() {
        guard CameraSourcePolicy.showsOverlay(enabled: model.cameraEnabled,
            running: model.camera.isRunning, recording: model.engine.state == .recording) else {
            hideCamera()
            return
        }
        prepareCamera()
        cameraPanel?.orderFrontRegardless()
        (cameraPanel?.contentView as? CameraDragView)?.updateEffectsVisibility()
        if let frame = cameraPanel?.frame {
            model.cameraPanelDidMove(AudioReactiveRingGeometry.faceFrame(for: frame))
        }
    }

    /// Bind and size the preview during warmup, without presenting its window.
    func prepareCamera() {
        guard model.cameraEnabled, model.camera.isRunning else { return }
        if cameraPanel == nil {
            let panel = Self.makePanel()
            panel.title = "Camera"
            panel.delegate = self
            let content = CameraDragView(frame: .zero)
            content.movementBounds = { [weak model = self.model] in model?.selectedDisplay?.frame }
            content.canMove = { [weak model = self.model] in model?.canMoveCamera == true }
            content.onResize = { [weak model = self.model] in model?.resizeCamera(to: $0) }
            panel.contentView = content
            cameraPanel = panel
        }
        let content = cameraPanel?.contentView as? CameraDragView
        content?.configure(session: model.camera.session, effectState: model.engine.cameraEffect)
        moveCamera(to: model.cameraPlacement)
        content?.layoutSubtreeIfNeeded()
    }

    func moveCamera(to anchor: CGPoint) {
        (cameraPanel?.contentView as? CameraDragView)?.movementContextDidChange()
        guard let panel = cameraPanel, let display = model.selectedDisplay else { return }
        isConstraining = true
        let faceFrame = CameraPlacementGeometry.frame(size: model.cameraPanelSize, anchor: anchor, within: display.frame)
        panel.setFrame(AudioReactiveRingGeometry.outerFrame(for: faceFrame), display: true)
        isConstraining = false
        panel.invalidateShadow()
    }

    func windowDidMove(_ notification: Notification) {
        guard !isConstraining, let panel = notification.object as? NSPanel, panel === cameraPanel,
              let display = model.selectedDisplay else { return }
        guard model.canMoveCamera else {
            moveCamera(to: model.cameraPlacement)
            return
        }
        let clamped = CameraDragView.clampedPanelFrame(panel.frame, within: display.frame)
        if clamped != panel.frame {
            isConstraining = true
            panel.setFrame(clamped, display: true)
            isConstraining = false
        }
        model.cameraPanelDidMove(AudioReactiveRingGeometry.faceFrame(for: panel.frame))
    }

    func showRecordingControls() {
        if controlsPanel == nil {
            let panel = Self.makePanel()
            panel.title = "Recording controls"
            panel.contentView = NSHostingView(rootView: RecordingControlsView(model: model, engine: model.engine))
            panel.setContentSize(CGSize(width: 242, height: 56))
            controlsPanel = panel
        }
        if let frame = model.selectedDisplay?.frame {
            controlsPanel?.setFrameOrigin(CGPoint(x: frame.midX - 121, y: frame.minY + 28))
        }
        controlsPanel?.orderFrontRegardless()
    }

    func hideCamera(keepingSession: Bool = false) {
        if !keepingSession { (cameraPanel?.contentView as? CameraDragView)?.suspend() }
        cameraPanel?.orderOut(nil)
    }
    func hideRecordingControls() { controlsPanel?.orderOut(nil) }
    func close() {
        (cameraPanel?.contentView as? CameraDragView)?.dismantle()
        cameraPanel?.close()
        controlsPanel?.close()
        cameraPanel = nil
        controlsPanel = nil
    }

    static func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        // Space membership alone does not join another app's window set.
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications]
        return panel
    }
}

/// Own the mouse event even when the camera's embedded NSView is the deepest view.
final class CameraDragView: NSView {
    var movementBounds: (() -> CGRect?)?
    var canMove: (() -> Bool)?
    var onResize: ((CGRect) -> Void)?
    let cameraView = FloatingCameraView(frame: .zero)
    private struct Drag {
        let region: CameraResizeGeometry.Region
        let pointer: CGPoint
        let panelFrame: CGRect
        let faceFrame: CGRect
        let displayFrame: CGRect
    }
    private var drag: Drag?
    private var cancelledUntilMouseUp = false
    private var isSuspended = false
    private var isDismantled = false
    private var hoverTrackingArea: NSTrackingArea?
    private static let borderWidth: CGFloat = 5

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        cameraView.frame = bounds
        cameraView.autoresizingMask = [.width, .height]
        addSubview(cameraView)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("Camera. Drag to move. Drag the border to resize.")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    var faceFrame: CGRect { AudioReactiveRingGeometry.faceFrame(for: bounds) }

    override func layout() {
        super.layout()
        cameraView.frame = bounds
        movementContextDidChange()
        window?.invalidateCursorRects(for: self)
    }

    func configure(session: AVCaptureSession, effectState: CameraEffectState) {
        guard !isDismantled else { return }
        isSuspended = false
        movementContextDidChange()
        cameraView.configure(session: session, effectState: effectState)
    }

    func updateEffectsVisibility() { cameraView.updateEffectsVisibility() }
    func suspend() {
        cancelDrag()
        isSuspended = true
        cameraView.suspend()
    }
    func dismantle() {
        cancelDrag()
        isDismantled = true
        cameraView.dismantle()
    }

    static func clampedPanelFrame(_ panelFrame: CGRect, within displayFrame: CGRect) -> CGRect {
        OverlayGeometry.clampedFrame(panelFrame, within: displayFrame,
                                     inset: CameraPlacementGeometry.defaultOuterInset)
    }

    override var mouseDownCanMoveWindow: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isSuspended, !isDismantled else { return nil }
        let local = convert(point, from: superview)
        guard CameraResizeGeometry.region(at: local, face: faceFrame,
                                          edgeWidth: Self.borderWidth) != nil else { return nil }
        return self
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        cancelDrag()
        window?.acceptsMouseMovedEvents = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea { removeTrackingArea(hoverTrackingArea) }
        let tracking = NSTrackingArea(rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect],
            owner: self, userInfo: nil)
        addTrackingArea(tracking)
        hoverTrackingArea = tracking
    }

    /// The pointer and starting artwork stay in screen coordinates as the panel changes size.
    @discardableResult
    func beginDrag(at pointer: CGPoint) -> Bool {
        guard !isSuspended, !isDismantled, !cancelledUntilMouseUp, drag == nil,
              canMove?() == true, let window, let display = movementBounds?(),
              pointer.x.isFinite, pointer.y.isFinite else { return false }
        let face = window.convertToScreen(convert(faceFrame, to: nil))
        guard let region = CameraResizeGeometry.region(at: pointer, face: face,
                                                       edgeWidth: Self.borderWidth) else { return false }
        drag = Drag(region: region, pointer: pointer, panelFrame: window.frame,
                    faceFrame: face, displayFrame: display)
        return true
    }

    func continueDrag(at pointer: CGPoint) {
        movementContextDidChange()
        guard let drag, let window else { return }
        guard pointer.x.isFinite, pointer.y.isFinite else { cancelDrag(); return }
        switch drag.region {
        case .move:
            let proposed = drag.panelFrame.offsetBy(dx: pointer.x - drag.pointer.x,
                                                     dy: pointer.y - drag.pointer.y)
            // Clamp before setting the frame so no intermediate frame enters another screen.
            window.setFrame(Self.clampedPanelFrame(proposed, within: drag.displayFrame), display: true)
        case .resize:
            let face = CameraResizeGeometry.resizedFace(drag.faceFrame, from: drag.pointer,
                                                        to: pointer, within: drag.displayFrame)
            guard !face.isEmpty else { return }
            onResize?(face)
        }
    }

    func endDrag() {
        drag = nil
        cancelledUntilMouseUp = false
    }

    /// A resize's own panel/layout updates keep the same physical display and must not cancel it.
    func movementContextDidChange() {
        guard let drag else { return }
        guard !isSuspended, !isDismantled, canMove?() == true, window != nil,
              movementBounds?() == drag.displayFrame else { cancelDrag(); return }
    }

    private func cancelDrag() {
        if drag != nil { cancelledUntilMouseUp = true }
        drag = nil
    }

    override func mouseDown(with event: NSEvent) {
        beginDrag(at: NSEvent.mouseLocation)
        updateCursor(at: NSEvent.mouseLocation)
    }
    override func mouseDragged(with event: NSEvent) {
        continueDrag(at: NSEvent.mouseLocation)
        updateCursor(at: NSEvent.mouseLocation)
    }
    override func mouseUp(with event: NSEvent) {
        endDrag()
        updateCursor(at: NSEvent.mouseLocation)
    }
    override func mouseEntered(with event: NSEvent) { updateCursor(at: NSEvent.mouseLocation) }
    override func mouseMoved(with event: NSEvent) { updateCursor(at: NSEvent.mouseLocation) }
    override func cursorUpdate(with event: NSEvent) { updateCursor(at: NSEvent.mouseLocation) }
    override func mouseExited(with event: NSEvent) {
        if drag == nil { NSCursor.arrow.set() }
    }
    private func updateCursor(at pointer: CGPoint) {
        movementContextDidChange()
        guard !isSuspended, !isDismantled, canMove?() == true, let window else {
            NSCursor.arrow.set()
            return
        }
        if let drag {
            if drag.region == .move { NSCursor.closedHand.set() }
            else {
                CameraResizeCursor.cursor(at: drag.pointer, face: drag.faceFrame,
                                          edgeWidth: Self.borderWidth).set()
            }
            return
        }
        let local = convert(window.convertPoint(fromScreen: pointer), from: nil)
        CameraResizeCursor.cursor(at: local, face: faceFrame, edgeWidth: Self.borderWidth).set()
    }
    override func accessibilityFrame() -> NSRect {
        guard let window else { return .zero }
        return window.convertToScreen(convert(faceFrame, to: nil))
    }
}

/// Keeps the ring outside the circular camera mask in a transparent native panel.
final class FloatingCameraView: NSView {
    let contentLayer = CALayer()
    let contentMask = CAShapeLayer()
    let previewLayer = AVCaptureVideoPreviewLayer()
    let ringLayer = AudioReactiveRingLayer()
    private let borderLayer = CAShapeLayer()
    private lazy var ringAnimator = CameraRingAnimator(view: self, ringLayer: ringLayer)

    override var isOpaque: Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.addSublayer(ringLayer)
        layer?.addSublayer(contentLayer)
        contentLayer.mask = contentMask
        contentMask.fillColor = NSColor.black.cgColor
        contentLayer.addSublayer(previewLayer)
        previewLayer.videoGravity = .resizeAspectFill
        layer?.addSublayer(borderLayer)
        borderLayer.fillColor = nil
        borderLayer.strokeColor = NSColor.white.withAlphaComponent(0.8).cgColor
        borderLayer.lineWidth = 2
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(session: AVCaptureSession, effectState: CameraEffectState) {
        if previewLayer.session !== session { previewLayer.session = session }
        ringAnimator.configure(effectState: effectState, enabled: true)
        updateGeometry()
    }

    func updateEffectsVisibility() { ringAnimator.updateVisibility() }

    func suspend() {
        ringAnimator.configure(effectState: nil, enabled: false)
        previewLayer.session = nil
    }

    func dismantle() {
        ringAnimator.dismantle()
        previewLayer.session = nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        ringAnimator.windowDidChange()
    }

    override func viewDidHide() {
        super.viewDidHide()
        ringAnimator.updateVisibility()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        ringAnimator.updateVisibility()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateGeometry()
    }

    override func layout() {
        super.layout()
        updateGeometry()
    }

    private func updateGeometry() {
        let face = AudioReactiveRingGeometry.faceFrame(for: bounds)
        let local = CGRect(origin: .zero, size: face.size)
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        contentLayer.frame = face
        contentMask.frame = local
        contentMask.path = CGPath(ellipseIn: local, transform: nil)
        previewLayer.frame = local
        borderLayer.frame = face
        borderLayer.path = CGPath(ellipseIn: local.insetBy(dx: 1, dy: 1), transform: nil)
        for drawingLayer in [contentLayer, contentMask, previewLayer, borderLayer] {
            drawingLayer.contentsScale = scale
        }
        ringLayer.configure(around: face, contentsScale: scale)
        if let connection = previewLayer.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
        CATransaction.commit()
    }
}

private struct RecordingControlsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var engine: RecordingEngine

    var body: some View {
        HStack(spacing: 11) {
            Circle().fill(.white).frame(width: 7, height: 7)
            Text(model.countdown?.statusText ?? (engine.state == .stopping ? "Saving…" : model.preparing ? "Starting…" : formatDuration(engine.elapsed)))
                .font(.system(size: 12)).monospacedDigit()
            Spacer(minLength: 0)
            Button { model.showStudio() } label: { Image(systemName: "switch.2").font(.system(size: 14)) }
                .buttonStyle(.plain).help("Camera and audio controls").accessibilityLabel("Open camera and audio controls")
                .disabled(engine.state == .stopping)
            Button { model.toggleRecording() } label: {
                Image(systemName: model.preparing ? "xmark" : "stop.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.black)
                    .frame(width: 30, height: 30)
                    .background(.white, in: RoundedRectangle(cornerRadius: 2))
            }
            .buttonStyle(.plain).disabled(engine.state == .stopping)
            .accessibilityLabel(model.preparing ? "Cancel recording" : "Stop recording")
        }
        .foregroundStyle(.white).padding(.horizontal, 16)
        .frame(width: 242, height: 56)
        .background(InkSurface(cornerRadius: 2))
    }
}

func formatDuration(_ seconds: TimeInterval) -> String {
    let value = max(0, Int(seconds))
    if value >= 3600 { return String(format: "%d:%02d:%02d", value / 3600, value / 60 % 60, value % 60) }
    return String(format: "%02d:%02d", value / 60, value % 60)
}
