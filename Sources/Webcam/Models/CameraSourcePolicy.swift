/// Keeps camera readiness separate from the screen recording and rejects stale
/// enable completions after an Off, Stop, or newer enable request.
struct CameraSourcePolicy {
    private var generation = 0

    mutating func beginEnable() -> Int {
        generation += 1
        return generation
    }

    mutating func invalidate() { generation += 1 }

    func acceptsCompletion(_ request: Int, enabled: Bool, recording: Bool) -> Bool {
        enabled && recording && generation == request
    }

    static func isReadyForRecording(enabled: Bool, running: Bool) -> Bool {
        !enabled || running
    }

    static func showsOverlay(enabled: Bool, running: Bool, recording: Bool) -> Bool {
        enabled && running && recording
    }
}
