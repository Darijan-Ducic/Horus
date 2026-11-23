import AppKit
import AVFoundation
import Combine
import SwiftUI

struct DisplayOption: Identifiable {
    let id: CGDirectDisplayID
    let name: String
    let frame: CGRect
    let pixelSize: CGSize
}

struct CameraOption: Identifiable {
    let id: String
    let name: String
}

enum CameraSize: String, CaseIterable {
    case small = "S", medium = "M", large = "L"
    var width: CGFloat {
        switch self { case .small: return 160; case .medium: return 220; case .large: return 300 }
    }
}

@MainActor
final class AppModel: ObservableObject {
    let camera = CameraService()
    let engine = RecordingEngine()
    let isDemo: Bool
    @Published private(set) var displays: [DisplayOption] = []
    @Published private(set) var cameras: [CameraOption] = []
    @Published var selectedDisplayID: CGDirectDisplayID = 0 {
        didSet { if !isBusy { repositionOverlay() } }
    }
    @Published var selectedCameraID = ""
    @Published var cameraEnabled = true
    @Published var microphoneEnabled = true
    @Published var systemAudioEnabled = true
    @Published var microphoneGain: Double = 1 {
        didSet { updateAudioGains() }
    }
    @Published var systemGain: Double = 1 {
        didSet { updateAudioGains() }
    }
    @Published var cameraShape: CameraShape = .circle {
        didSet { updateOverlayStyle() }
    }
    @Published var cameraSize: CameraSize = .medium {
        didSet { updateOverlayStyle() }
    }
    @Published private(set) var countdown: Int?
    @Published private(set) var preparing = false
    @Published var errorMessage: String?
    @Published var savedURL: URL?
    var reopenStudio: (() -> Void)?
    private var startTask: Task<Void, Never>?
    private var startedCameraForRecording = false
    private var subscriptions = Set<AnyCancellable>()
    private lazy var overlay = OverlayController(model: self)

    var isBusy: Bool { preparing || countdown != nil || engine.state != .idle }
    var canAdjustMix: Bool { !preparing && engine.state != .starting && engine.state != .stopping }
    var selectedDisplay: DisplayOption? { displays.first { $0.id == selectedDisplayID } }
    var cameraPanelSize: CGSize {
        CGSize(width: cameraSize.width, height: cameraShape == .circle ? cameraSize.width : cameraSize.width * 0.75)
    }
    var statusText: String {
        if isDemo { return "Anteprima dimostrativa" }
        if let countdown { return "Si parte tra \(countdown)…" }
        if preparing || engine.state == .starting { return "Preparazione…" }
        switch engine.state {
        case .recording: return "Registrazione in corso"
        case .stopping: return "Salvataggio in Download…"
        default: return "Pronto quando vuoi"
        }
    }

    init(isDemo: Bool = CommandLine.arguments.contains("--demo")) {
        self.isDemo = isDemo
        if isDemo {
            cameraShape = .circle
            microphoneGain = 0.85
            systemGain = 0.55
            systemAudioEnabled = true
        }
        refreshDevices()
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
                    let capturedDisplayRemoved = self.isBusy && !NSScreen.screens.contains { $0.displayID == self.selectedDisplayID }
                    if capturedDisplayRemoved {
                        await self.stopRecording()
                        self.errorMessage = "Lo schermo è stato scollegato. La registrazione è stata interrotta."
                    }
                    self.refreshDevices()
                }
            }.store(in: &subscriptions)
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            NotificationCenter.default.publisher(for: name)
                .sink { [weak self] _ in
                    Task { @MainActor in
                        guard let self, !self.isBusy else { return }
                        self.refreshDevices()
                    }
                }.store(in: &subscriptions)
        }
    }

    func refreshDevices() {
        displays = NSScreen.screens.map {
            DisplayOption(id: $0.displayID, name: $0.localizedName, frame: $0.frame,
                          pixelSize: CGSize(width: CGDisplayPixelsWide($0.displayID), height: CGDisplayPixelsHigh($0.displayID)))
        }
        if !displays.contains(where: { $0.id == selectedDisplayID }) {
            selectedDisplayID = NSScreen.main?.displayID ?? displays.first?.id ?? 0
        }
        let discovery = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera], mediaType: .video, position: .unspecified)
        cameras = discovery.devices.map { CameraOption(id: $0.uniqueID, name: $0.localizedName) }
        if !cameras.contains(where: { $0.id == selectedCameraID }) {
            selectedCameraID = AVCaptureDevice.default(for: .video)?.uniqueID ?? cameras.first?.id ?? ""
        }
    }

    func activateCamera() {
        guard !isBusy, !camera.isStarting else { return }
        cameraEnabled = true
        if isDemo { overlay.showCamera(); return }
        Task {
            await camera.start(deviceID: selectedCameraID.isEmpty ? nil : selectedCameraID)
            if camera.isRunning { overlay.showCamera() }
        }
    }

    func setCameraEnabled(_ enabled: Bool) {
        guard !isBusy else { return }
        cameraEnabled = enabled
        if enabled { activateCamera() }
        else { camera.stop(); overlay.hideCamera() }
    }

    func changeCamera() {
        guard camera.isRunning, !isBusy else { return }
        camera.stop()
        activateCamera()
    }

    func toggleRecording() {
        if isBusy { Task { await stopRecording() } }
        else { startRecording() }
    }

    func startRecording() {
        guard !isDemo else {
            errorMessage = "Questa è un’anteprima dimostrativa senza acquisizione. Riapri Webcam normalmente per registrare."
            return
        }
        guard !isBusy, !camera.isStarting, selectedDisplay != nil else { return }
        errorMessage = nil
        engine.errorMessage = nil
        savedURL = nil
        preparing = true
        startedCameraForRecording = cameraEnabled && !camera.isRunning
        startTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if Task.isCancelled && self.startedCameraForRecording {
                    self.camera.stop()
                    self.overlay.hideCamera()
                }
                self.startedCameraForRecording = false
                self.preparing = false
                self.countdown = nil
                self.startTask = nil
            }
            if self.cameraEnabled {
                await self.camera.start(deviceID: self.selectedCameraID.isEmpty ? nil : self.selectedCameraID)
                guard !Task.isCancelled else { return }
                guard self.camera.isRunning else {
                    self.errorMessage = self.camera.errorMessage ?? "Attiva una fotocamera oppure disabilita la webcam."
                    return
                }
                self.overlay.showCamera()
            }
            for remaining in (1...3).reversed() {
                guard !Task.isCancelled else { return }
                self.countdown = remaining
                self.overlay.showRecordingControls()
                do { try await Task.sleep(for: .seconds(1)) }
                catch { return }
            }
            guard !Task.isCancelled else { return }
            self.countdown = nil
            do {
                try await self.engine.start(displayID: self.selectedDisplayID, camera: self.camera,
                    overlayRect: self.overlay.normalizedCameraRect, shape: self.cameraShape,
                    microphone: self.microphoneEnabled, systemAudio: self.systemAudioEnabled,
                    microphoneGain: self.microphoneGain, systemGain: self.systemGain)
                if Task.isCancelled {
                    await self.engine.stop()
                    return
                }
                self.overlay.showRecordingControls()
                NSApp.windows.first(where: { $0.identifier?.rawValue == "studio" || $0.title == "Webcam" })?.miniaturize(nil)
            } catch {
                self.overlay.hideRecordingControls()
                if !(error is CancellationError) && !Task.isCancelled {
                    self.errorMessage = error.localizedDescription
                }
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
        countdown = nil
        if let pendingStart { await pendingStart.value }
        await engine.stop()
        overlay.hideRecordingControls()
        showStudio()
    }

    func overlayDidMove() {
        engine.updateOverlay(rect: overlay.normalizedCameraRect, shape: cameraShape)
    }

    private func updateAudioGains() {
        engine.updateAudioGains(microphone: microphoneGain, system: systemGain)
    }

    func repositionOverlay() { overlay.moveToSelectedDisplay() }
    func updateOverlayStyle() { overlay.updateStyle(); overlayDidMove() }
    func showCameraOverlay() { if camera.isRunning || isDemo { overlay.showCamera() } }
    func openDownloads() {
        if let url = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first {
            NSWorkspace.shared.open(url)
        }
    }
    func showStudio() {
        reopenStudio?()
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { $0.title == "Webcam" }) {
            window.deminiaturize(nil)
            window.makeKeyAndOrderFront(nil)
        }
    }
    func openPrivacy(_ permission: String) {
        let suffix = permission.isEmpty ? "" : "?Privacy_\(permission)"
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security\(suffix)") else { return }
        NSWorkspace.shared.open(url)
    }
    func shutdown() { camera.stop(); overlay.close() }
    func finishForTermination() async {
        await stopRecording()
        // A second quit/stop while the writer is finalizing must still await it.
        while engine.state == .stopping { try? await Task.sleep(for: .milliseconds(100)) }
        shutdown()
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}
