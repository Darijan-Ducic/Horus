import Foundation

/// One writer-produced visual state, shared by the saved movie and desktop camera.
struct CameraEffectFrame: Equatable, Sendable {
    let level: Double
    let hostTime: Double
    let isVisible: Bool

    init(level: Double, hostTime: Double, isVisible: Bool = true) {
        self.level = level.isFinite ? min(1, max(0, level)) : 0
        self.hostTime = hostTime.isFinite ? max(0, hostTime) : 0
        self.isVisible = isVisible
    }

    static let quiet = CameraEffectFrame(level: 0, hostTime: 0)
    static let hidden = CameraEffectFrame(level: 0, hostTime: 0, isVisible: false)
}

/// A small transport box. Reading it never advances the writer-owned envelope.
final class CameraEffectState: @unchecked Sendable {
    private let lock = NSLock()
    private var frame = CameraEffectFrame.hidden
    private var visibilityEnabled = true

    func publish(_ frame: CameraEffectFrame) {
        lock.lock()
        defer { lock.unlock() }
        guard visibilityEnabled else { return }
        self.frame = frame
    }

    /// Off rejects a render that was prepared before the synchronous microphone gate changed.
    func setVisibilityEnabled(_ enabled: Bool) {
        lock.lock()
        defer { lock.unlock() }
        if !enabled { frame = .hidden }
        else if !visibilityEnabled || !frame.isVisible { frame = .quiet }
        visibilityEnabled = enabled
    }

    func snapshot() -> CameraEffectFrame {
        lock.lock()
        defer { lock.unlock() }
        return frame
    }

    func reset() {
        lock.lock()
        frame = .hidden
        lock.unlock()
    }
}

/// Receives microphone RMS on the movie queue; no audio is captured or played here.
struct VoiceActivityEnvelope {
    private static let attack: Double = 0.04
    private static let release: Double = 0.18
    private static let staleAfter: Double = 0.18
    private var target: Double = 0
    private var level: Double = 0
    private var latestCaptureTime: Double?
    private var latestSampleTime: Double?
    private var advancedTime: Double?

    mutating func ingest(rms: Double, at hostSeconds: Double) {
        guard hostSeconds.isFinite, hostSeconds >= 0,
              latestCaptureTime.map({ hostSeconds >= $0 }) ?? true else { return }
        // PCM can arrive after a video frame whose timestamp falls inside that PCM packet.
        // Order packets by capture PTS, but start visual freshness at the monotonic envelope time.
        // Otherwise a continuously delayed microphone can be stale before it ever attacks.
        let time = max(hostSeconds, advancedTime ?? hostSeconds)
        advance(to: time)
        latestCaptureTime = hostSeconds
        latestSampleTime = time
        let amplitude = rms.isFinite ? min(1, max(0, rms)) : 0
        let decibels = amplitude > 0 ? 20 * log10(amplitude) : -Double.infinity
        target = min(1, max(0, (decibels + 50) / 40))
    }

    mutating func frame(at hostSeconds: Double, microphoneEnabled: Bool) -> CameraEffectFrame {
        guard microphoneEnabled else {
            reset()
            return CameraEffectFrame(level: 0, hostTime: hostSeconds, isVisible: false)
        }
        guard hostSeconds.isFinite, hostSeconds >= 0 else {
            reset()
            return .quiet
        }
        guard advancedTime.map({ hostSeconds >= $0 }) ?? true else {
            return CameraEffectFrame(level: 0, hostTime: hostSeconds)
        }
        advance(to: hostSeconds)
        return CameraEffectFrame(level: level, hostTime: hostSeconds)
    }

    mutating func reset() {
        target = 0
        level = 0
        latestCaptureTime = nil
        latestSampleTime = nil
        advancedTime = nil
    }

    private mutating func advance(to time: Double) {
        guard let previous = advancedTime else {
            advancedTime = time
            return
        }
        guard time > previous else { return }
        if let latestSampleTime {
            let expires = latestSampleTime + Self.staleAfter
            let activeEnd = min(time, expires)
            if activeEnd > previous { smooth(toward: target, duration: activeEnd - previous) }
            let releaseStart = max(previous, expires)
            if time > releaseStart { smooth(toward: 0, duration: time - releaseStart) }
        } else {
            smooth(toward: 0, duration: time - previous)
        }
        advancedTime = time
    }

    private mutating func smooth(toward target: Double, duration: Double) {
        let timeConstant = target > level ? Self.attack : Self.release
        level = target + (level - target) * exp(-duration / timeConstant)
        if level < 0.00001 { level = 0 }
    }
}
