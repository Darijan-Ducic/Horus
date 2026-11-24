import AppKit
import AVFoundation
import Combine
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    let camera = CameraService()
    let engine = RecordingEngine()
    let cameraPanelSize = CGSize(width: 220, height: 220)
    @Published private(set) var availableDisplays: [CaptureDisplay] = []
    @Published private(set) var isChoosingDisplay = false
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
    private var screenSelection = ScreenSelection()
    private var invalidatedDisplayMessage: String?
    private var handlingDisplayChange = false
    private var subscriptions = Set<AnyCancellable>()
    private lazy var overlay = OverlayController(model: self)
    private let countdownOverlay = CountdownOverlay()
    private let recordingCountdown = RecordingCountdown()

    var isBusy: Bool { isChoosingDisplay || preparing || countdown != nil || engine.state != .idle }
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
        refreshDisplayInventory()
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
            if state != .recording { self.overlay.hideCamera() }
            if state == .idle {
                self.overlay.hideRecordingControls()
                // @Published delivers the new value before engine.state changes.
                Task { @MainActor [weak self] in
                    guard let self, self.engine.state == .idle, !self.preparing else { return }
                    self.releaseDisplayLock()
                    self.showStudio()
                }
            }
        }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    await self.screenParametersChanged()
                }
            }.store(in: &subscriptions)
    }

    private func refreshDisplayInventory() {
        screenSelection.refresh(NSScreen.screens.map { screen in
            CaptureDisplay(id: screen.displayID, frame: screen.frame, name: screen.localizedName,
                           pixelSize: CGSize(width: CGDisplayPixelsWide(screen.displayID),
                                             height: CGDisplayPixelsHigh(screen.displayID)),
                           backingScale: screen.backingScaleFactor)
        })
        availableDisplays = screenSelection.availableDisplays
        selectedDisplay = screenSelection.selectedDisplay
        if !screenSelection.isLocked { overlay.moveCamera(to: cameraPlacement) }
    }

    private func releaseDisplayLock() {
        screenSelection.unlock()
        refreshDisplayInventory()
    }

    private func screenParametersChanged() async {
        refreshDisplayInventory()
        guard screenSelection.isLocked, !screenSelection.lockedTargetIsValid else { return }
        let message = displayChangeMessage()
        invalidatedDisplayMessage = message
        overlay.hideCamera()
        guard !handlingDisplayChange else { return }
        handlingDisplayChange = true
        await stopRecording()
        errorMessage = message
        handlingDisplayChange = false
    }

    private func displayChangeMessage() -> String {
        if let target = screenSelection.lockedDisplay,
           availableDisplays.contains(where: { $0.id == target.id }) {
            return "The selected screen's layout or resolution changed. Recording has stopped. Any captured video will be saved."
        }
        return "The selected screen was disconnected. Recording has stopped. Any captured video will be saved."
    }

    /// Re-resolve after every suspended startup operation; never fall back to another screen.
    private func currentRecordingDisplay() throws -> CaptureDisplay {
        refreshDisplayInventory()
        if let invalidatedDisplayMessage {
            throw RecordingStartupError.displayUnavailable(invalidatedDisplayMessage)
        }
        guard screenSelection.lockedTargetIsValid, let target = screenSelection.lockedDisplay,
              let display = availableDisplays.first(where: { $0.id == target.id }) else {
            let message = displayChangeMessage()
            invalidatedDisplayMessage = message
            throw RecordingStartupError.displayUnavailable(message)
        }
        return display
    }

    func activateCamera() {
        guard !preparing, countdown == nil, engine.state == .idle,
              !camera.isStarting, !camera.isRunning else { return }
        Task {
            await camera.start()
        }
    }

    func moveCamera(to anchor: CGPoint) {
        guard canMoveCamera, anchor.x.isFinite, anchor.y.isFinite else { return }
        guard let display = selectedDisplay else {
            // Placement is a relative preference even before a physical screen is chosen.
            cameraPlacement = CGPoint(x: min(1, max(0, anchor.x)), y: min(1, max(0, anchor.y)))
            return
        }
        let frame = OverlayGeometry.frame(size: cameraPanelSize, anchor: anchor, within: display.frame)
        cameraPlacement = OverlayGeometry.anchor(for: frame, within: display.frame)
        overlay.moveCamera(to: cameraPlacement)
        updateRecordedPlacement()
    }

    func cameraPanelDidMove(_ frame: CGRect) {
        guard canMoveCamera, let display = selectedDisplay else { return }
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
        guard !isBusy, !camera.isStarting, !updatingAudio else { return }
        errorMessage = nil
        engine.errorMessage = nil
        savedURL = nil
        refreshDisplayInventory()
        guard !availableDisplays.isEmpty else {
            errorMessage = "No screen is available to record. Connect a screen and try again."
            return
        }
        if screenSelection.requiresChoice {
            isChoosingDisplay = true
            showStudio()
            return
        }
        // A fresh Record action may automatically choose its only connected screen.
        screenSelection.choose(id: availableDisplays[0].id)
        guard let display = screenSelection.lockSelection() else { return }
        selectedDisplay = display
        beginRecording(display: display)
    }

    func chooseDisplay(id: CGDirectDisplayID) {
        guard isChoosingDisplay, screenSelection.choose(id: id) else { return }
        selectedDisplay = screenSelection.selectedDisplay
        overlay.moveCamera(to: cameraPlacement)
    }

    func confirmDisplaySelection() {
        guard isChoosingDisplay, !camera.isStarting, !updatingAudio else { return }
        refreshDisplayInventory()
        guard let display = screenSelection.lockSelection() else {
            errorMessage = "The selected screen is no longer available. Choose a connected screen."
            return
        }
        selectedDisplay = display
        // Clear the chooser before starting so its dismissal cannot cancel startup.
        isChoosingDisplay = false
        beginRecording(display: display)
    }

    func cancelDisplaySelection() {
        guard isChoosingDisplay else { return }
        isChoosingDisplay = false
        overlay.hideCamera()
        showStudio()
    }

    private func beginRecording(display: CaptureDisplay) {
        guard !preparing, startTask == nil, engine.state == .idle else { return }
        invalidatedDisplayMessage = nil
        overlay.hideCamera()
        overlay.moveCamera(to: cameraPlacement)
        preparing = true
        startedCameraForRecording = !camera.isRunning
        startTask = Task { [weak self] in
            guard let self else { return }
            var recordingStarted = false
            defer {
                self.countdownOverlay.hide()
                if !recordingStarted {
                    self.overlay.hideRecordingControls()
                    self.overlay.hideCamera()
                    if self.startedCameraForRecording {
                        self.camera.stop()
                    }
                }
                self.startedCameraForRecording = false
                self.preparing = false
                self.countdown = nil
                self.startTask = nil
                if !recordingStarted, self.engine.state == .idle { self.releaseDisplayLock() }
            }
            do {
                _ = try self.currentRecordingDisplay()
                await self.camera.start()
                try Task.checkCancellation()
                _ = try self.currentRecordingDisplay()
                guard self.camera.isRunning else {
                    throw RecordingStartupError.cameraUnavailable(self.camera.errorMessage)
                }
                try await self.engine.preparePermissions(microphone: self.microphoneEnabled)
                try Task.checkCancellation()
                _ = try self.currentRecordingDisplay()
                try await self.recordingCountdown.run { remaining in
                    self.countdown = remaining
                    // The locked frame is valid until a topology change cancels this run.
                    self.countdownOverlay.show(number: remaining, on: display.frame)
                    self.overlay.showRecordingControls()
                }
                // Remove the last digit before ScreenCaptureKit or a movie writer starts.
                self.countdownOverlay.hide()
                self.countdown = nil
                try Task.checkCancellation()
                let currentDisplay = try self.currentRecordingDisplay()
                guard self.camera.isRunning else {
                    throw RecordingStartupError.cameraUnavailable(self.camera.errorMessage)
                }
                try await self.engine.start(displayID: currentDisplay.id, camera: self.camera,
                    overlayRect: self.overlay.normalizedCameraRect, shape: .circle,
                    microphone: self.microphoneEnabled, systemAudio: self.systemAudioEnabled)
                if Task.isCancelled { await self.engine.stop(); return }
                _ = try self.currentRecordingDisplay()
                guard self.camera.isRunning else {
                    throw RecordingStartupError.cameraUnavailable(self.camera.errorMessage)
                }
                recordingStarted = true
                self.updateRecordedPlacement()
                self.overlay.showCamera()
                self.overlay.showRecordingControls()
                NSApp.windows.first(where: { $0.identifier?.rawValue == "studio" || $0.title == "Horus" })?.miniaturize(nil)
            } catch {
                self.overlay.hideCamera()
                self.overlay.hideRecordingControls()
                if self.engine.state != .idle { await self.engine.stop() }
                if !(error is CancellationError) && !Task.isCancelled { self.errorMessage = error.localizedDescription }
                self.showStudio()
            }
        }
    }

    func stopRecording() async {
        // Hide synchronously, before awaiting startup, ScreenCaptureKit or movie saving.
        overlay.hideCamera()
        if isChoosingDisplay { cancelDisplaySelection(); return }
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
        if engine.state == .idle { releaseDisplayLock() }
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
        isChoosingDisplay = false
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
    case displayUnavailable(String)

    var errorDescription: String? {
        switch self {
        case .cameraUnavailable(let message):
            return message ?? "Camera access is required. Enable Horus in Privacy Settings."
        case .displayUnavailable(let message):
            return message
        }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}
