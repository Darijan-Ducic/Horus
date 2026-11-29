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
        let frame = OverlayGeometry.frame(size: model.cameraPanelSize,
            anchor: model.cameraPlacement, within: display.frame)
        return OverlayGeometry.normalizedRect(panelFrame: frame, displayFrame: display.frame)
    }

    func showCamera() {
        guard CameraSourcePolicy.showsOverlay(enabled: model.cameraEnabled,
            running: model.camera.isRunning, recording: model.engine.state == .recording) else {
            hideCamera()
            return
        }
        if cameraPanel == nil {
            let panel = makePanel()
            panel.title = "Camera"
            panel.delegate = self
            let content = CameraDragView(frame: .zero)
            content.movementBounds = { [weak model = self.model] in model?.selectedDisplay?.frame }
            content.canMove = { [weak model = self.model] in model?.canMoveCamera == true }
            panel.contentView = content
            cameraPanel = panel
        }
        let content = cameraPanel?.contentView as? CameraDragView
        content?.configure(session: model.camera.session, effectState: model.engine.cameraEffect)
        moveCamera(to: model.cameraPlacement)
        cameraPanel?.orderFrontRegardless()
        content?.updateEffectsVisibility()
        if let frame = cameraPanel?.frame {
            model.cameraPanelDidMove(AudioReactiveRingGeometry.faceFrame(for: frame))
        }
    }

    func moveCamera(to anchor: CGPoint) {
        guard let panel = cameraPanel, let display = model.selectedDisplay else { return }
        isConstraining = true
        let faceFrame = OverlayGeometry.frame(size: model.cameraPanelSize, anchor: anchor, within: display.frame)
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
            let panel = makePanel()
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

    func hideCamera() {
        (cameraPanel?.contentView as? CameraDragView)?.suspend()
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

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        return panel
    }
}

/// Own the mouse event even when the camera's embedded NSView is the deepest view.
final class CameraDragView: NSView {
    var movementBounds: (() -> CGRect?)?
    var canMove: (() -> Bool)?
    let cameraView = FloatingCameraView(frame: .zero)
    private var dragOrigin: CGPoint?
    private var initialFrame: CGRect?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        cameraView.frame = bounds
        cameraView.autoresizingMask = [.width, .height]
        addSubview(cameraView)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("Camera. Drag to move.")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    var faceFrame: CGRect { AudioReactiveRingGeometry.faceFrame(for: bounds) }

    override func layout() {
        super.layout()
        cameraView.frame = bounds
    }

    func configure(session: AVCaptureSession, effectState: CameraEffectState) {
        cameraView.configure(session: session, effectState: effectState)
    }

    func updateEffectsVisibility() { cameraView.updateEffectsVisibility() }
    func suspend() { cameraView.suspend() }
    func dismantle() { cameraView.dismantle() }

    static func clampedPanelFrame(_ panelFrame: CGRect, within displayFrame: CGRect) -> CGRect {
        let face = AudioReactiveRingGeometry.faceFrame(for: panelFrame)
        return AudioReactiveRingGeometry.outerFrame(for:
            OverlayGeometry.clampedFrame(face, within: displayFrame, inset: 24))
    }

    override var mouseDownCanMoveWindow: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        let face = faceFrame
        let radius = min(face.width, face.height) / 2
        guard radius > 0, hypot(local.x - face.midX, local.y - face.midY) <= radius else { return nil }
        return self
    }
    override func mouseDown(with event: NSEvent) {
        guard canMove?() == true, let window else { return }
        dragOrigin = NSEvent.mouseLocation
        initialFrame = window.frame
    }
    override func mouseDragged(with event: NSEvent) {
        guard canMove?() == true, let window, let dragOrigin, let initialFrame,
              let bounds = movementBounds?() else { return }
        let pointer = NSEvent.mouseLocation
        let proposed = initialFrame.offsetBy(dx: pointer.x - dragOrigin.x, dy: pointer.y - dragOrigin.y)
        // Clamp before setting the frame so no intermediate drag frame enters another screen.
        window.setFrame(Self.clampedPanelFrame(proposed, within: bounds), display: true)
    }
    override func mouseUp(with event: NSEvent) {
        dragOrigin = nil
        initialFrame = nil
    }
    override func resetCursorRects() { addCursorRect(faceFrame, cursor: .openHand) }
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
