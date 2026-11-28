import SwiftUI
import AppKit

enum StudioTheme {
    static let paper = Color.white
    static let ink = Color.black
    static let muted = Color.black.opacity(0.55)
    static let accent = Color.black
    static let line = Color.black.opacity(0.14)
}

struct StudioView: View {
    @Environment(\.openWindow) private var openWindow
    @ObservedObject var model: AppModel
    @ObservedObject var camera: CameraService
    @ObservedObject var engine: RecordingEngine

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                if let logo = HorusBrand.logo {
                    Image(nsImage: logo)
                        .resizable().interpolation(.high).scaledToFit()
                        .frame(width: 32, height: 26)
                        .accessibilityHidden(true)
                }
                Text("Horus").font(.system(size: 14, weight: .semibold))
                Spacer()
                Text(model.statusText).font(.system(size: 12)).monospacedDigit()
                    .foregroundStyle(engine.state == .recording ? StudioTheme.accent : StudioTheme.muted)
            }
            CameraPlacementView(model: model, camera: camera)
                .aspectRatio(model.selectedDisplay.map { $0.frame.width / $0.frame.height } ?? 1.6, contentMode: .fit)
            VStack(spacing: 12) {
                Toggle("Microphone", isOn: Binding(get: { model.microphoneEnabled }, set: model.setMicrophoneEnabled))
                Toggle("Mac Audio", isOn: Binding(get: { model.systemAudioEnabled }, set: model.setSystemAudioEnabled))
            }
            .font(.system(size: 12))
            .toggleStyle(PencilSwitchStyle())
            .frame(width: 220)
            .frame(maxWidth: .infinity)
            .disabled(!model.canToggleAudio)
            Button { model.toggleRecording() } label: {
                HStack(spacing: 8) {
                    if engine.state == .stopping { ProgressView().controlSize(.small).colorScheme(.dark) }
                    else {
                        Image(systemName: model.preparing || model.isChoosingDisplay ? "xmark" : model.isBusy ? "stop.fill" : "record.circle")
                            .font(.system(size: 16))
                    }
                    Text(engine.state == .stopping ? "Saving…" : model.preparing || model.isChoosingDisplay ? "Cancel" : model.isBusy ? "Stop" : "Record")
                        .font(.system(size: 14, weight: .semibold))
                }
                .frame(maxWidth: .infinity).frame(height: 44)
                .foregroundStyle(.white)
                .background { InkSurface() }
                .contentShape(RoundedRectangle(cornerRadius: 2))
            }
            .buttonStyle(.plain)
            .disabled(engine.state == .stopping || model.availableDisplays.isEmpty || (camera.isStarting && !model.isBusy) || (model.updatingAudio && !model.isBusy))
            .keyboardShortcut("r", modifiers: [.command, .shift])
            if let url = model.savedURL {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(StudioTheme.ink)
                    Text("Saved to Downloads").font(.system(size: 12))
                    Spacer()
                    Button("Open") { NSWorkspace.shared.open(url) }.buttonStyle(.link)
                    Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: { Image(systemName: "folder") }
                        .buttonStyle(.plain).help("Show in Finder")
                }
            }
        }
        .padding(22).frame(width: 380)
        .background(StudioTheme.paper).foregroundStyle(StudioTheme.ink).tint(StudioTheme.accent)
        .environment(\.locale, Locale(identifier: "en"))
        .onAppear { model.reopenStudio = { openWindow(id: "studio") } }
        .sheet(isPresented: Binding(
            get: { model.isChoosingDisplay },
            set: { if !$0 { model.cancelDisplaySelection() } }
        )) {
            ScreenPickerView(model: model, camera: camera)
        }
        .alert("Horus", isPresented: Binding(
            get: { model.errorMessage != nil || engine.errorMessage != nil || camera.errorMessage != nil },
            set: { if !$0 { clearErrors() } }
        )) {
            Button("OK", role: .cancel) { clearErrors() }
            Button("Privacy Settings") { model.openPrivacy() }
        } message: { Text(model.errorMessage ?? engine.errorMessage ?? camera.errorMessage ?? "") }
    }

    private func clearErrors() { model.errorMessage = nil; engine.errorMessage = nil; camera.errorMessage = nil }
}

struct CameraPlacementView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var camera: CameraService
    @State private var dragStart: CGPoint?

    var body: some View {
        GeometryReader { geometry in
            let area = CGRect(origin: .zero, size: geometry.size)
            let display = model.selectedDisplay?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
            let scale = geometry.size.width / max(1, display.width)
            let desktopCamera = OverlayGeometry.frame(size: model.cameraPanelSize, anchor: model.cameraPlacement, within: display)
            let diameter = desktopCamera.width * scale
            let inset = 24 * scale
            let placement = OverlayGeometry.frame(size: CGSize(width: diameter, height: diameter),
                anchor: model.cameraPlacement, within: area, inset: inset)
            ZStack(alignment: .topLeading) {
                Rectangle().fill(StudioTheme.paper)
                ZStack {
                    if camera.isRunning { CameraPreview(session: camera.session).allowsHitTesting(false) }
                    else {
                        PencilFill()
                        VStack(spacing: 5) {
                            if camera.isStarting { ProgressView().controlSize(.small).colorScheme(.dark) }
                            else { Image(systemName: "video").font(.system(size: 18, weight: .light)) }
                        }.foregroundStyle(.white)
                    }
                }
                .frame(width: diameter, height: diameter)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 2))
                .compositingGroup()
                .shadow(color: .black.opacity(0.14), radius: 7, y: 3)
                .contentShape(Circle())
                .position(x: placement.midX, y: area.height - placement.midY)
                .onTapGesture { if !camera.isRunning { model.activateCamera() } }
                .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .named("cameraPlacement"))
                    .onChanged { drag in
                        guard model.canMoveCamera else { return }
                        if dragStart == nil { dragStart = model.cameraPlacement }
                        var frame = OverlayGeometry.frame(size: CGSize(width: diameter, height: diameter),
                            anchor: dragStart ?? model.cameraPlacement, within: area, inset: inset)
                        frame.origin.x += drag.translation.width
                        frame.origin.y -= drag.translation.height
                        model.moveCamera(to: OverlayGeometry.anchor(for: frame, within: area, inset: inset))
                    }
                    .onEnded { _ in dragStart = nil })
                .help("Drag to move your camera")
                .accessibilityLabel(camera.isRunning ? "Camera preview. Drag to move." : "Enable camera. Drag to position.")
                .accessibilityAction(named: Text("Enable camera")) { model.activateCamera() }
                if !camera.isRunning && !camera.isStarting {
                    Button("Enable camera") { model.activateCamera() }
                        .font(.system(size: 12)).buttonStyle(.plain)
                        .padding(12)
                }
            }
            .frame(width: area.width, height: area.height, alignment: .topLeading)
            .clipped()
            .overlay {
                Rectangle().strokeBorder(StudioTheme.ink, lineWidth: 1)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .coordinateSpace(name: "cameraPlacement")
        }
    }
}
