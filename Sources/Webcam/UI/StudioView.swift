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
        VStack(spacing: 8) {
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
                    .lineLimit(1)
                    .foregroundStyle(engine.state == .recording ? StudioTheme.accent : StudioTheme.muted)
            }
            .contentShape(Rectangle())
            .gesture(WindowDragGesture())
            .allowsWindowActivationEvents()
            CameraPlacementView(model: model, camera: camera)
                .aspectRatio(model.selectedDisplay.map { $0.frame.width / $0.frame.height } ?? 1.6, contentMode: .fit)
            VStack(spacing: 6) {
                Toggle("Camera", isOn: Binding(get: { model.cameraEnabled }, set: model.setCameraEnabled))
                    .disabled(!model.canToggleCamera)
                Toggle("Microphone", isOn: Binding(get: { model.microphoneEnabled }, set: model.setMicrophoneEnabled))
                    .disabled(!model.canToggleAudio)
                Toggle("Mac Audio", isOn: Binding(get: { model.systemAudioEnabled }, set: model.setSystemAudioEnabled))
                    .disabled(!model.canToggleAudio)
            }
            .font(.system(size: 12))
            .toggleStyle(PencilSwitchStyle())
            .frame(width: 220)
            .frame(maxWidth: .infinity)
            if model.availableDisplays.count > 1 {
                RecordingScreenMenu(
                    options: model.recordingDisplayOptions,
                    selectedID: model.selectedDisplay?.id,
                    isEnabled: model.canSelectDisplay,
                    onSelect: { model.selectRecordingDisplay(id: $0) }
                )
            }
            Button { model.toggleRecording() } label: {
                HStack(spacing: 8) {
                    if engine.state == .stopping { ProgressView().controlSize(.small).colorScheme(.dark) }
                    else {
                        Image(systemName: model.preparing ? "xmark" : model.isBusy ? "stop.fill" : "record.circle")
                            .font(.system(size: 16))
                    }
                    Text(engine.state == .stopping ? "Saving…" : model.preparing ? "Cancel" : model.isBusy ? "Stop" : "Record")
                        .font(.system(size: 14, weight: .semibold))
                }
                .frame(maxWidth: .infinity).frame(height: 44)
                .foregroundStyle(.white)
                .background { InkSurface() }
                .contentShape(RoundedRectangle(cornerRadius: 2))
            }
            .buttonStyle(.plain)
            .disabled(engine.state == .stopping || model.availableDisplays.isEmpty || (model.cameraEnabled && (camera.isStarting || model.updatingCamera) && !model.isBusy) || (model.updatingAudio && !model.isBusy))
            .help("Start or stop recording with ⌘R while Horus is active.")
            // Keep the same space before and after a recording is saved so the
            // preview and controls retain their geometry. Empty means no actions.
            ZStack {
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
            .frame(maxWidth: .infinity)
            .frame(height: 20)
        }
        .padding(22)
        .frame(width: StudioWindowPolicy.contentSize.width, height: StudioWindowPolicy.contentSize.height)
        .background(StudioTheme.paper).foregroundStyle(StudioTheme.ink).tint(StudioTheme.accent)
        .background { StudioWindowConfiguration().frame(width: 0, height: 0) }
        .environment(\.locale, Locale(identifier: "en"))
        .onAppear { model.reopenStudio = { openWindow(id: "studio") } }
        .alert("Horus", isPresented: Binding(
            get: { model.errorMessage != nil || engine.errorMessage != nil || camera.errorMessage != nil },
            set: { if !$0 { clearErrors() } }
        )) {
            Button("OK", role: .cancel) { clearErrors() }
            if let settingsURL = privacySettingsURL {
                Button("Privacy Settings") { NSWorkspace.shared.open(settingsURL) }
            }
        } message: { Text(alertMessage ?? "") }
    }

    private var alertMessage: String? { model.errorMessage ?? engine.errorMessage ?? camera.errorMessage }

    private var privacySettingsURL: URL? {
        guard let alertMessage else { return nil }
        let settingsPrefix = "Allow Horus in System Settings → Privacy & Security → "
        let anchor: String
        if alertMessage.hasPrefix(settingsPrefix + "Screen & System Audio Recording") {
            anchor = "Privacy_ScreenCapture"
        } else if alertMessage.hasPrefix(settingsPrefix + "Microphone") {
            anchor = "Privacy_Microphone"
        } else if alertMessage.hasPrefix(settingsPrefix + "Camera") {
            anchor = "Privacy_Camera"
        } else {
            return nil
        }
        return URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?\(anchor)")
    }

    private func clearErrors() { model.errorMessage = nil; engine.errorMessage = nil; camera.errorMessage = nil }
}

struct CameraPlacementView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var camera: CameraService

    var body: some View {
        GeometryReader { geometry in
            CameraPlacementCanvas(
                session: camera.session,
                cameraState: model.cameraEnabled ? .positioning : .disabled,
                displayFrame: model.selectedDisplay?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900),
                panelSize: model.cameraPanelSize,
                anchor: model.cameraPlacement,
                canMove: model.canMoveCamera,
                onMove: { model.moveCamera(to: $0) },
                onActivate: { model.activateCamera() },
                effectState: model.engine.cameraEffect,
                onResize: { model.resizeCamera(to: $0) }
            )
            .frame(width: geometry.size.width, height: geometry.size.height)
            .overlay(alignment: .topLeading) {
                if !model.cameraEnabled {
                    Text("Screen only")
                        .font(.system(size: 12)).foregroundStyle(StudioTheme.muted)
                        .padding(12)
                }
            }
        }
    }
}
