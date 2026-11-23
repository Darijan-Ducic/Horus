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
        guard model.cameraEnabled, let panel = cameraPanel, let display = model.selectedDisplay else { return .zero }
        return OverlayGeometry.normalizedRect(panelFrame: panel.frame, displayFrame: display.frame)
    }

    func showCamera() {
        if cameraPanel == nil {
            let panel = makePanel()
            panel.title = "Webcam mobile"
            panel.isMovableByWindowBackground = true
            panel.delegate = self
            panel.contentView = CameraDragView(rootView: FloatingCameraView(model: model, camera: model.camera))
            cameraPanel = panel
            moveToSelectedDisplay()
        }
        updateStyle()
        cameraPanel?.orderFrontRegardless()
        model.overlayDidMove()
    }

    func updateStyle() {
        guard let panel = cameraPanel, let display = model.selectedDisplay else { return }
        var frame = panel.frame
        let center = CGPoint(x: frame.midX, y: frame.midY)
        frame.size = model.cameraPanelSize
        frame.origin = CGPoint(x: center.x - frame.width / 2, y: center.y - frame.height / 2)
        panel.setFrame(OverlayGeometry.clampedFrame(frame, within: display.frame), display: true)
        panel.invalidateShadow()
    }

    func moveToSelectedDisplay() {
        guard let display = model.selectedDisplay else { return }
        cameraPanel?.setFrame(OverlayGeometry.defaultFrame(in: display.frame, size: model.cameraPanelSize), display: true)
        positionControls(in: display.frame)
        model.overlayDidMove()
    }

    func windowDidMove(_ notification: Notification) {
        guard !isConstraining, let panel = notification.object as? NSPanel, panel === cameraPanel,
              let display = model.selectedDisplay else { return }
        let clamped = OverlayGeometry.clampedFrame(panel.frame, within: display.frame)
        if clamped != panel.frame {
            isConstraining = true
            panel.setFrame(clamped, display: true)
            isConstraining = false
        }
        model.overlayDidMove()
    }

    func showRecordingControls() {
        if controlsPanel == nil {
            let panel = makePanel()
            panel.title = "Controlli registrazione Webcam"
            panel.contentView = NSHostingView(rootView: RecordingControlsView(model: model, engine: model.engine))
            panel.setContentSize(CGSize(width: 334, height: 64))
            controlsPanel = panel
        }
        if let display = model.selectedDisplay { positionControls(in: display.frame) }
        controlsPanel?.orderFrontRegardless()
    }

    private func positionControls(in frame: CGRect) {
        controlsPanel?.setFrameOrigin(CGPoint(x: frame.midX - 167, y: frame.minY + 28))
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

private final class CameraDragView<Content: View>: NSHostingView<Content> {
    override var mouseDownCanMoveWindow: Bool { true }
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
}

private struct FloatingCameraView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var camera: CameraService

    var body: some View {
        ZStack(alignment: .bottom) {
            CameraFeedView(session: camera.session, isDemo: model.isDemo)
            Text("Trascina per spostare")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(.black.opacity(0.4), in: Capsule())
                .padding(.bottom, 10)
                .opacity(model.engine.state == .recording ? 0 : 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: model.cameraShape == .circle ? 1000 : 22))
        .overlay {
            RoundedRectangle(cornerRadius: model.cameraShape == .circle ? 1000 : 22)
                .strokeBorder(.white.opacity(0.7), lineWidth: 2)
        }
        .accessibilityLabel("Anteprima webcam. Trascina per spostarla nello schermo selezionato.")
    }
}

private struct RecordingControlsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var engine: RecordingEngine

    var body: some View {
        HStack(spacing: 14) {
            Circle().fill(StudioTheme.orange).frame(width: 9, height: 9)
            if let count = model.countdown {
                Text("Si parte tra \(count)")
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
            } else {
                Text(engine.state == .stopping ? "Salvataggio…" : engine.state == .starting || model.preparing ? "Preparazione…" : formatDuration(engine.elapsed))
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
            }
            Spacer(minLength: 0)
            Button { model.showStudio() } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 31, height: 34)
                    .background(.white.opacity(0.08), in: Capsule())
            }
            .buttonStyle(.plain)
            .help("Apri il mixer audio")
            .accessibilityLabel("Apri il mixer audio")
            .disabled(engine.state == .stopping)
            Button { model.toggleRecording() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "stop.fill").font(.system(size: 9, weight: .bold))
                    Text(model.countdown != nil ? "Annulla" : "Stop").font(.system(size: 12, weight: .semibold))
                }
                .padding(.horizontal, 13).padding(.vertical, 10)
                .background(.white.opacity(0.12), in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(engine.state == .stopping)
            .accessibilityLabel("Interrompi la registrazione")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .frame(width: 334, height: 64)
        .background(StudioTheme.ink, in: Capsule())
    }
}

func formatDuration(_ seconds: TimeInterval) -> String {
    let value = max(0, Int(seconds))
    if value >= 3600 { return String(format: "%d:%02d:%02d", value / 3600, value / 60 % 60, value % 60) }
    return String(format: "%02d:%02d", value / 60, value % 60)
}
