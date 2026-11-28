import AppKit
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
            let content = CameraDragView(rootView: FloatingCameraView(camera: model.camera))
            content.movementBounds = { [weak model = self.model] in model?.selectedDisplay?.frame }
            content.canMove = { [weak model = self.model] in model?.canMoveCamera == true }
            panel.contentView = content
            cameraPanel = panel
        }
        moveCamera(to: model.cameraPlacement)
        cameraPanel?.orderFrontRegardless()
        if let frame = cameraPanel?.frame { model.cameraPanelDidMove(frame) }
    }

    func moveCamera(to anchor: CGPoint) {
        guard let panel = cameraPanel, let display = model.selectedDisplay else { return }
        isConstraining = true
        panel.setFrame(OverlayGeometry.frame(size: model.cameraPanelSize, anchor: anchor, within: display.frame), display: true)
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
        let clamped = OverlayGeometry.clampedFrame(panel.frame, within: display.frame, inset: 24)
        if clamped != panel.frame {
            isConstraining = true
            panel.setFrame(clamped, display: true)
            isConstraining = false
        }
        model.cameraPanelDidMove(panel.frame)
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

    func hideCamera() { cameraPanel?.orderOut(nil) }
    func hideRecordingControls() { controlsPanel?.orderOut(nil) }
    func close() { cameraPanel?.close(); controlsPanel?.close(); cameraPanel = nil; controlsPanel = nil }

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
private final class CameraDragView<Content: View>: NSHostingView<Content> {
    var movementBounds: (() -> CGRect?)?
    var canMove: (() -> Bool)?
    private var dragOrigin: CGPoint?
    private var initialFrame: CGRect?

    override var mouseDownCanMoveWindow: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        let radius = min(bounds.width, bounds.height) / 2
        guard radius > 0, hypot(local.x - bounds.midX, local.y - bounds.midY) <= radius else { return nil }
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
        window.setFrame(OverlayGeometry.clampedFrame(proposed, within: bounds, inset: 24), display: true)
    }
    override func mouseUp(with event: NSEvent) {
        dragOrigin = nil
        initialFrame = nil
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
}

private struct FloatingCameraView: View {
    @ObservedObject var camera: CameraService
    var body: some View {
        CameraPreview(session: camera.session)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.8), lineWidth: 2))
            .accessibilityLabel("Camera. Drag to move.")
    }
}

private struct RecordingControlsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var engine: RecordingEngine

    var body: some View {
        HStack(spacing: 11) {
            Circle().fill(.white).frame(width: 7, height: 7)
            Text(model.countdown.map { "Starting in \($0)" } ?? (engine.state == .stopping ? "Saving…" : model.preparing ? "Starting…" : formatDuration(engine.elapsed)))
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
