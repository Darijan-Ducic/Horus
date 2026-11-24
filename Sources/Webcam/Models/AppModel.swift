import AppKit
import AVFoundation
import Combine
import SwiftUI

struct CaptureDisplay {
    let id: CGDirectDisplayID
    let frame: CGRect
}

@MainActor
final class AppModel: ObservableObject {
    let camera = CameraService()
    let engine = RecordingEngine()
    let cameraPanelSize = CGSize(width: 220, height: 220)
    @Published private(set) var selectedDisplay: CaptureDisplay?
    @Published private(set) var cameraPlacement = CGPoint(x: 1, y: 0)
    @Published private(set) var microphoneEnabled = true
    @Published private(set) var systemAudioEnabled = true
    @Published private(set) var updatingAudio = false
    @Published private(set) var countdown: Int?
    @Published private(set) var preparing = false
    @Published var errorMessage: String?
    @Published var savedURL: URL?
    var reopenStudio: (() -> Void)?
    private var startTask: Task<Void, Never>?
    private var startedCameraForRecording = false
    private var subscriptions = Set<AnyCancellable>()
    private lazy var overlay = OverlayController(model: self)
    private let countdownOverlay = CountdownOverlay()
    private let recordingCountdown = RecordingCountdown()

    var isBusy: Bool { preparing || countdown != nil || engine.state != .idle }
    var canMoveCamera: Bool { engine.state != .stopping }
    var canToggleAudio: Bool { !preparing && !updatingAudio && engine.state != .starting && engine.state != .stopping }
    var statusText: String {
        if let countdown { return "Starting in \(countdown)…" }
        if preparing || engine.state == .starting { return "Starting…" }
        switch engine.state {
        case .recording: return formatDuration(engine.elapsed)
        case .stopping: return "Saving…"
        default: return "Ready"
        }
    }

    init() {
        refreshDisplay()
        engine.onFinished = { [weak self] url in
            self?.savedURL = url
            self?.overlay.hideRecordingControls()
            self?.showStudio()
        }
        engine.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &subscriptions)
        camera.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &subscriptions)
        camera.$isRunning.removeDuplicates().dropFirst().sink { [weak self] running in
            if !running { self?.overlay.hideCamera() }
        }.store(in: &subscriptions)
        engine.$state.removeDuplicates().sink { [weak self] state in
            guard let self else { return }
            if state == .idle {
                self.overlay.hideRecordingControls()
                if !self.preparing { self.showStudio() }
            }
        }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    if self.isBusy, let selected = self.selectedDisplay,
                       !NSScreen.screens.contains(where: { $0.displayID == selected.id }) {
                        await self.stopRecording()
                        self.errorMessage = "The recorded display was disconnected. Your recording has stopped."
                    }
                    if !self.isBusy { self.refreshDisplay() }
                }
            }.store(in: &subscriptions)
    }

    private func refreshDisplay() {
        let screen = NSScreen.screens.first(where: { $0.displayID == selectedDisplay?.id }) ?? NSScreen.main ?? NSScreen.screens.first
        selectedDisplay = screen.map { CaptureDisplay(id: $0.displayID, frame: $0.frame) }
        overlay.moveCamera(to: cameraPlacement)
    }

    func activateCamera() {
        guard !isBusy, !camera.isStarting, !camera.isRunning else { return }
        Task {
            await camera.start()
            if camera.isRunning { overlay.showCamera() }
        }
    }

    func moveCamera(to anchor: CGPoint) {
        guard canMoveCamera, let display = selectedDisplay else { return }
        let frame = OverlayGeometry.frame(size: cameraPanelSize, anchor: anchor, within: display.frame)
        cameraPlacement = OverlayGeometry.anchor(for: frame, within: display.frame)
        overlay.moveCamera(to: cameraPlacement)
        updateRecordedPlacement()
    }

    func cameraPanelDidMove(_ frame: CGRect) {
        guard let display = selectedDisplay else { return }
        cameraPlacement = OverlayGeometry.anchor(for: frame, within: display.frame)
        updateRecordedPlacement()
    }

    private func updateRecordedPlacement() {
        engine.updateOverlay(rect: overlay.normalizedCameraRect, shape: .circle)
    }

    func setMicrophoneEnabled(_ enabled: Bool) { setAudio(microphone: enabled, system: systemAudioEnabled) }
    func setSystemAudioEnabled(_ enabled: Bool) { setAudio(microphone: microphoneEnabled, system: enabled) }

    private func setAudio(microphone: Bool, system: Bool) {
        guard canToggleAudio else { return }
        let oldMicrophone = microphoneEnabled
        let oldSystem = systemAudioEnabled
        microphoneEnabled = microphone
        systemAudioEnabled = system
        guard engine.state == .recording else { return }
        updatingAudio = true
        Task {
            defer { updatingAudio = false }
            do { try await engine.setAudioEnabled(microphone: microphone, systemAudio: system) }
            catch {
                microphoneEnabled = oldMicrophone
                systemAudioEnabled = oldSystem
                if !(error is CancellationError) && engine.state == .recording {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    func toggleRecording() {
        if isBusy { Task { await stopRecording() } }
        else { startRecording() }
    }

    func startRecording() {
        guard !isBusy, !camera.isStarting, !updatingAudio, let display = selectedDisplay else { return }
        errorMessage = nil
        engine.errorMessage = nil
        savedURL = nil
        preparing = true
        startedCameraForRecording = !camera.isRunning
        startTask = Task { [weak self] in
            guard let self else { return }
            var recordingStarted = false
            defer {
                self.countdownOverlay.hide()
                if !recordingStarted {
                    self.overlay.hideRecordingControls()
                    if self.startedCameraForRecording {
                        self.camera.stop()
                        self.overlay.hideCamera()
                    }
                }
                self.startedCameraForRecording = false
                self.preparing = false
                self.countdown = nil
                self.startTask = nil
            }
            do {
                await self.camera.start()
                try Task.checkCancellation()
                guard self.camera.isRunning else {
                    throw RecordingStartupError.cameraUnavailable(self.camera.errorMessage)
                }
                try await self.engine.preparePermissions(microphone: self.microphoneEnabled)
                try Task.checkCancellation()
                self.overlay.showCamera()
                try await self.recordingCountdown.run { remaining in
                    self.countdown = remaining
                    self.countdownOverlay.show(number: remaining, on: display.frame)
                    self.overlay.showRecordingControls()
                }
                // Remove the last digit before ScreenCaptureKit or a movie writer starts.
                self.countdownOverlay.hide()
                self.countdown = nil
                try Task.checkCancellation()
                guard self.camera.isRunning else {
                    throw RecordingStartupError.cameraUnavailable(self.camera.errorMessage)
                }
                try await self.engine.start(displayID: display.id, camera: self.camera,
                    overlayRect: self.overlay.normalizedCameraRect, shape: .circle,
                    microphone: self.microphoneEnabled, systemAudio: self.systemAudioEnabled)
                if Task.isCancelled { await self.engine.stop(); return }
                recordingStarted = true
                self.updateRecordedPlacement()
                self.overlay.showRecordingControls()
                NSApp.windows.first(where: { $0.identifier?.rawValue == "studio" || $0.title == "Horus" })?.miniaturize(nil)
            } catch {
                self.overlay.hideRecordingControls()
                if !(error is CancellationError) && !Task.isCancelled { self.errorMessage = error.localizedDescription }
                self.showStudio()
            }
        }
    }

    func stopRecording() async {
        if engine.state == .stopping { return }
        let pendingStart = startTask
        pendingStart?.cancel()
        if pendingStart != nil && startedCameraForRecording {
            camera.stop()
            overlay.hideCamera()
        }
        countdownOverlay.hide()
        countdown = nil
        if let pendingStart { await pendingStart.value }
        await engine.stop()
        overlay.hideRecordingControls()
        showStudio()
    }

    func showStudio() {
        reopenStudio?()
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { $0.title == "Horus" }) {
            window.deminiaturize(nil)
            window.makeKeyAndOrderFront(nil)
        }
    }
    func openDownloads() {
        if let url = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first { NSWorkspace.shared.open(url) }
    }
    func openPrivacy() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security") { NSWorkspace.shared.open(url) }
    }
    func shutdown() {
        startTask?.cancel()
        countdown = nil
        countdownOverlay.close()
        camera.stop()
        overlay.close()
    }
    func finishForTermination() async {
        await stopRecording()
        while engine.state == .stopping { try? await Task.sleep(for: .milliseconds(100)) }
        shutdown()
    }
}

private enum RecordingStartupError: LocalizedError {
    case cameraUnavailable(String?)

    var errorDescription: String? {
        switch self {
        case .cameraUnavailable(let message):
            return message ?? "Camera access is required. Enable Horus in Privacy Settings."
        }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}
