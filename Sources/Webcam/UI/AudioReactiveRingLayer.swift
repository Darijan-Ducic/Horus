import AppKit
import QuartzCore

/// A vector sibling of the camera content; microphone ticks only replace its path.
final class AudioReactiveRingLayer: CAShapeLayer {
    private var faceRect = CGRect.zero
    private var effectFrame = CameraEffectFrame.hidden
    #if DEBUG
    private(set) var pathBuildCountForTesting = 0
    #endif

    override init() {
        super.init()
        fillColor = nil
        strokeColor = NSColor.white.cgColor
        lineCap = .round
        lineJoin = .round
        masksToBounds = false
        isHidden = true
    }

    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(around frame: CGRect, contentsScale: CGFloat) {
        let outer = AudioReactiveRingGeometry.outerFrame(for: frame)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.frame = outer
        self.contentsScale = contentsScale
        faceRect = frame.offsetBy(dx: -outer.minX, dy: -outer.minY)
        lineWidth = AudioReactiveRingGeometry.strokeWidth
            * min(frame.width, frame.height) / AudioReactiveRingGeometry.referenceDiameter
        updatePath()
        CATransaction.commit()
    }

    func update(frame: CameraEffectFrame) {
        guard frame != effectFrame || isHidden != !frame.isVisible else { return }
        let previous = effectFrame
        effectFrame = frame
        // Quiet artwork is independent of host time; keep polling for the next voice frame.
        if previous.isVisible, frame.isVisible, previous.level == 0, frame.level == 0,
           !isHidden, path != nil { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        isHidden = !frame.isVisible
        updatePath()
        CATransaction.commit()
    }

    private func updatePath() {
        guard effectFrame.isVisible else {
            path = nil
            return
        }
        #if DEBUG
        pathBuildCountForTesting += 1
        #endif
        path = AudioReactiveRingGeometry.path(around: faceRect,
            level: effectFrame.level, hostTime: effectFrame.hostTime)
    }
}

/// Polls the thread-safe frame box without invalidating the surrounding SwiftUI view.
/// A hidden, closed, detached, or occluded preview owns no running timer.
final class CameraRingAnimator {
    private weak var view: NSView?
    private let ringLayer: AudioReactiveRingLayer
    private var effectState: CameraEffectState?
    private var enabled = false
    private var timer: Timer?
    private var windowObservers: [NSObjectProtocol] = []

    var isPolling: Bool { timer != nil }

    init(view: NSView, ringLayer: AudioReactiveRingLayer) {
        self.view = view
        self.ringLayer = ringLayer
    }

    deinit {
        timer?.invalidate()
        windowObservers.forEach(NotificationCenter.default.removeObserver)
    }

    func configure(effectState: CameraEffectState?, enabled: Bool) {
        self.effectState = effectState
        self.enabled = enabled
        updateVisibility()
    }

    func windowDidChange() {
        windowObservers.forEach(NotificationCenter.default.removeObserver)
        windowObservers.removeAll()
        if let window = view?.window {
            let center = NotificationCenter.default
            windowObservers.append(center.addObserver(forName: NSWindow.didChangeOcclusionStateNotification,
                object: window, queue: .main) { [weak self] _ in self?.updateVisibility() })
            windowObservers.append(center.addObserver(forName: NSWindow.willCloseNotification,
                object: window, queue: .main) { [weak self] _ in self?.stop() })
        }
        updateVisibility()
    }

    func updateVisibility() {
        guard enabled, effectState != nil, let view, let window = view.window,
              window.isVisible, window.occlusionState.contains(.visible),
              !view.isHiddenOrHasHiddenAncestor else {
            stop()
            return
        }
        updateRing()
        guard timer == nil else { return }
        // Muted frames still need polling here so Mic On is detected without rebuilding the view.
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in self?.updateRing() }
        timer.tolerance = 0.004
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func dismantle() {
        stop()
        effectState = nil
        enabled = false
        windowObservers.forEach(NotificationCenter.default.removeObserver)
        windowObservers.removeAll()
    }

    private func updateRing() {
        ringLayer.update(frame: effectState?.snapshot() ?? .hidden)
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        ringLayer.update(frame: .hidden)
    }
}
