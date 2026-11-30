import AppKit
import AVFoundation
import Combine
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    let camera = CameraService()
    let engine = RecordingEngine()
    @Published private(set) var cameraDiameter: CGFloat = CameraResizeGeometry.defaultDiameter
    var cameraPanelSize: CGSize { CGSize(width: cameraDiameter, height: cameraDiameter) }
    @Published private(set) var availableDisplays: [CaptureDisplay] = []
    @Published private(set) var selectedDisplay: CaptureDisplay?
    @Published private(set) var cameraPlacement = CGPoint(x: 1, y: 0)
    @Published private(set) var cameraEnabled = true
    @Published private(set) var microphoneEnabled = true
    @Published private(set) var systemAudioEnabled = true
    @Published private(set) var updatingCamera = false
    @Published private(set) var updatingAudio = false
    @Published private(set) var countdown: RecordingCountdown.Phase?
    @Published private(set) var preparing = false
    @Published var errorMessage: String?
    @Published var savedURL: URL?
    var reopenStudio: (() -> Void)?
    private var startTask: Task<Void, Never>?
    private var cameraTask: Task<Void, Never>?
    private var cameraSourcePolicy = CameraSourcePolicy()
    private var screenSelection = ScreenSelection()
    private var invalidatedDisplayMessage: String?
    private var handlingDisplayChange = false
    private var subscriptions = Set<AnyCancellable>()
    private lazy var overlay = OverlayController(model: self)
    private let countdownOverlay = CountdownOverlay()
    private let recordingCountdown = RecordingCountdown()

    var isBusy: Bool { preparing || countdown != nil || engine.state != .idle }
    var recordingDisplayOptions: [RecordingDisplayOption] { screenSelection.displayOptions }
    var selectedDisplayOption: RecordingDisplayOption? { screenSelection.selectedDisplayOption }
    var canSelectDisplay: Bool { !isBusy }
    var canMoveCamera: Bool { cameraEnabled && engine.state != .stopping }
    // Keep Off available while an enable request is awaiting camera permission.
    var canToggleCamera: Bool { !preparing && engine.state != .starting && engine.state != .stopping }
    var canToggleAudio: Bool { !preparing && !updatingAudio && engine.state != .starting && engine.state != .stopping }
    var statusText: String {
        if let countdown { return countdown.statusText }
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
        engine.onCaptureStopped = { [weak self] in
            // The writer has retained its final frame; release hardware before saving.
            self?.cancelCameraEnable()
            self?.camera.stop()
        }
        engine.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &subscriptions)
        camera.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &subscriptions)
        camera.$isRunning.removeDuplicates().dropFirst().sink { [weak self] running in
            guard let self, !running else { return }
            // Intentional Stop retains the writer's final camera frame while saving.
            if self.engine.state == .recording || self.engine.state == .starting {
                self.engine.setCameraEnabled(false)
            }
            self.overlay.hideCamera()
        }.store(in: &subscriptions)
        engine.$state.removeDuplicates().dropFirst().sink { [weak self] state in
            guard let self else { return }
            if state != .recording {
                self.overlay.hideCamera(keepingSession: state == .starting && self.preparing)
            }
            if state == .stopping {
                if self.cancelCameraEnable() {
                    self.engine.setCameraEnabled(false)
                    self.camera.stop()
                }
            }
            if state == .idle {
                self.cancelCameraEnable()
                self.camera.stop()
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
            let mode = CGDisplayCopyDisplayMode(screen.displayID)
            return CaptureDisplay(id: screen.displayID, frame: screen.frame, name: screen.localizedName,
                           pixelSize: CGSize(width: mode?.pixelWidth ?? CGDisplayPixelsWide(screen.displayID),
                                             height: mode?.pixelHeight ?? CGDisplayPixelsHigh(screen.displayID)),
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
        setCameraEnabled(true)
    }

    func setCameraEnabled(_ enabled: Bool) {
        if !enabled {
            // Close the writer gate before releasing the session or awaiting anything.
            engine.setCameraEnabled(false)
            cameraEnabled = false
            overlay.hideCamera()
            cancelCameraEnable()
            camera.stop()
            camera.errorMessage = nil
            return
        }
        guard canToggleCamera else { return }
        cameraEnabled = true
        // At rest this switch is a recording preference, with no permission or session work.
        guard engine.state == .recording else { return }
        if camera.isRunning {
            engine.setCameraEnabled(true)
            overlay.showCamera()
            return
        }
        guard !updatingCamera, !camera.isStarting else { return }
        let request = cameraSourcePolicy.beginEnable()
        updatingCamera = true
        engine.setCameraEnabled(false)
        overlay.hideCamera()
        cameraTask = Task { [weak self] in
            guard let self, !Task.isCancelled,
                  self.cameraSourcePolicy.acceptsCompletion(request, enabled: self.cameraEnabled,
                    recording: self.engine.state == .recording) else { return }
            await self.camera.start()
            guard !Task.isCancelled,
                  self.cameraSourcePolicy.acceptsCompletion(request, enabled: self.cameraEnabled,
                    recording: self.engine.state == .recording) else { return }
            self.updatingCamera = false
            self.cameraTask = nil
            guard self.camera.isRunning else {
                let message = RecordingStartupError.cameraUnavailable(self.camera.errorMessage).localizedDescription
                self.setCameraEnabled(false)
                self.errorMessage = message
                return
            }
            self.engine.setCameraEnabled(true)
            self.overlay.showCamera()
        }
    }

    @discardableResult
    private func cancelCameraEnable() -> Bool {
        let wasUpdating = updatingCamera
        cameraSourcePolicy.invalidate()
        cameraTask?.cancel()
        cameraTask = nil
        updatingCamera = false
        return wasUpdating
    }

    private func requireCameraIfEnabled() throws {
        guard CameraSourcePolicy.isReadyForRecording(enabled: cameraEnabled, running: camera.isRunning) else {
            let failure = RecordingStartupError.cameraUnavailable(camera.errorMessage)
            setCameraEnabled(false)
            throw failure
        }
    }

    func moveCamera(to anchor: CGPoint) {
        guard canMoveCamera, anchor.x.isFinite, anchor.y.isFinite else { return }
        guard let display = selectedDisplay else {
            // Placement is a relative preference even before a physical screen is chosen.
            cameraPlacement = CGPoint(x: min(1, max(0, anchor.x)), y: min(1, max(0, anchor.y)))
            return
        }
        let frame = CameraPlacementGeometry.frame(size: cameraPanelSize, anchor: anchor, within: display.frame)
        cameraPlacement = CameraPlacementGeometry.anchor(for: frame, within: display.frame)
        overlay.moveCamera(to: cameraPlacement)
        updateRecordedPlacement()
    }

    func cameraPanelDidMove(_ frame: CGRect) {
        guard canMoveCamera, let display = selectedDisplay else { return }
        cameraPlacement = CameraPlacementGeometry.anchor(for: frame, within: display.frame)
        updateRecordedPlacement()
    }

    func resizeCamera(to frame: CGRect) {
        guard canMoveCamera, frame.origin.x.isFinite, frame.origin.y.isFinite,
              frame.width.isFinite, frame.height.isFinite,
              frame.width > 0, frame.height > 0,
              abs(frame.width - frame.height) < 0.001 else { return }
        guard let display = selectedDisplay else {
            cameraDiameter = CameraResizeGeometry.clampedDiameter(frame.width)
            return
        }
        let fitted = CameraResizeGeometry.fittedFace(frame, within: display.frame)
        guard !fitted.isEmpty else { return }
        cameraDiameter = CameraResizeGeometry.clampedDiameter(fitted.width)
        cameraPlacement = CameraPlacementGeometry.anchor(for: fitted, within: display.frame)
        overlay.moveCamera(to: cameraPlacement)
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
        guard engine.state != .stopping else { return }
        if isBusy { Task { await stopRecording() } }
        else { startRecording() }
    }

    func startRecording() {
        guard !isBusy, (!cameraEnabled || (!camera.isStarting && !updatingCamera)), !updatingAudio else { return }
        errorMessage = nil
        engine.errorMessage = nil
        savedURL = nil
        refreshDisplayInventory()
        guard !availableDisplays.isEmpty else {
            errorMessage = "No screen is available to record. Connect a screen and try again."
            return
        }
        guard let display = screenSelection.lockSelection() else { return }
        selectedDisplay = display
        beginRecording(display: display)
    }

    func selectRecordingDisplay(id: CGDirectDisplayID) {
        guard canSelectDisplay, screenSelection.choose(id: id) else { return }
        selectedDisplay = screenSelection.selectedDisplay
        overlay.moveCamera(to: cameraPlacement)
    }

    private func beginRecording(display: CaptureDisplay) {
        guard !preparing, startTask == nil, engine.state == .idle else { return }
        invalidatedDisplayMessage = nil
        overlay.hideCamera()
        overlay.moveCamera(to: cameraPlacement)
        preparing = true
        // Hide before scheduling permission prompts or the first countdown phase.
        StudioWindowPolicy.hideStudio(in: NSApp.windows)
        startTask = Task { [weak self] in
            guard let self else { return }
            var recordingStarted = false
            defer {
                self.countdownOverlay.hide()
                if !recordingStarted {
                    self.overlay.hideRecordingControls()
                    self.overlay.hideCamera()
                    self.cancelCameraEnable()
                    self.camera.stop()
                }
                self.preparing = false
                self.countdown = nil
                self.startTask = nil
                if !recordingStarted, self.engine.state == .idle { self.releaseDisplayLock() }
            }
            do {
                try await RecordingCameraStartup.run(
                    preparePermissions: {
                        _ = try self.currentRecordingDisplay()
                        if self.cameraEnabled {
                            let authorized = await self.camera.requestPermissionIfNeeded()
                            try Task.checkCancellation()
                            _ = try self.currentRecordingDisplay()
                            if self.cameraEnabled && !authorized {
                                let failure = RecordingStartupError.cameraUnavailable(self.camera.errorMessage)
                                self.setCameraEnabled(false)
                                throw failure
                            }
                        }
                        try await self.engine.preparePermissions(microphone: self.microphoneEnabled)
                        try Task.checkCancellation()
                        _ = try self.currentRecordingDisplay()
                    },
                    prepareCamera: {
                        _ = try self.currentRecordingDisplay()
                        if self.cameraEnabled { await self.camera.start() }
                        try Task.checkCancellation()
                        _ = try self.currentRecordingDisplay()
                        try self.requireCameraIfEnabled()
                        if self.cameraEnabled {
                            self.overlay.prepareCamera()
                            try await self.camera.waitForFirstFrame()
                        }
                    },
                    prepareCapture: {
                        let currentDisplay = try self.currentRecordingDisplay()
                        try await self.engine.prepare(displayID: currentDisplay.id, camera: self.camera,
                            overlayRect: self.overlay.normalizedCameraRect, shape: .circle,
                            microphone: self.microphoneEnabled, systemAudio: self.systemAudioEnabled,
                            cameraEnabled: self.cameraEnabled)
                    },
                    countdown: {
                        try await self.recordingCountdown.run { phase in
                            self.countdown = phase
                            // The locked frame is valid until a topology change cancels this run.
                            self.countdownOverlay.show(phase: phase, on: display.frame)
                            self.overlay.showRecordingControls()
                        }
                    },
                    hideCountdown: {
                        self.countdownOverlay.hide()
                        self.countdown = nil
                    },
                    startRecording: {
                        try Task.checkCancellation()
                        _ = try self.currentRecordingDisplay()
                        try self.requireCameraIfEnabled()
                        try self.engine.beginRecording()
                        recordingStarted = true
                        self.updateRecordedPlacement()
                        self.overlay.showCamera()
                        self.overlay.showRecordingControls()
                    })
                if Task.isCancelled { await self.engine.stop(); return }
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
        // An enabled camera remains available for the writer's final frame. An
        // unfinished enable stays gated off and cannot complete after Stop.
        if cancelCameraEnable() {
            engine.setCameraEnabled(false)
            camera.stop()
        }
        if engine.state == .stopping { return }
        let pendingStart = startTask
        pendingStart?.cancel()
        if engine.state != .recording {
            camera.stop()
        }
        countdownOverlay.hide()
        countdown = nil
        if let pendingStart { await pendingStart.value }
        await engine.stop()
        camera.stop()
        overlay.hideRecordingControls()
        if engine.state == .idle { releaseDisplayLock() }
        showStudio()
    }

    func showStudio() {
        reopenStudio?()
        NSApp.activate(ignoringOtherApps: true)
        if let window = StudioWindowPolicy.studioWindow(in: NSApp.windows) {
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
        cancelCameraEnable()
        engine.setCameraEnabled(false)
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

/// Warms the camera during the countdown; recording waits for both to finish.
@MainActor
enum RecordingCameraStartup {
    static func run(preparePermissions: () async throws -> Void,
                    prepareCamera: @MainActor () async throws -> Void,
                    prepareCapture: @MainActor () async throws -> Void,
                    countdown: () async throws -> Void,
                    hideCountdown: () -> Void,
                    startRecording: () throws -> Void) async throws {
        try Task.checkCancellation()
        try await preparePermissions()
        try Task.checkCancellation()
        var countdownHidden = false
        defer { if !countdownHidden { hideCountdown() } }
        async let cameraReady: Void = prepareCamera()
        async let captureReady: Void = prepareCapture()
        try await countdown()
        try await cameraReady
        try await captureReady
        hideCountdown()
        countdownHidden = true
        try Task.checkCancellation()
        try startRecording()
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
